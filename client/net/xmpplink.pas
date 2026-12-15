{ XMPP link for the client: login, roster (read and edit), presence, SendIQ matched by id
  and from (SPEC 9.2), answers to disco#info / ping / roster pushes and
  service-unavailable for everything else (SPEC 9.3), remote-UI pushes. }
unit xmpplink;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, contnrs, ExtCtrls, DOM, uxmpp, xmltag, ruimodel, ruiparser;

type
  TIqReplyEvent = procedure(Sender: TObject; const IqType, From: string;
    Payload: TXMLTag; Ctx: TObject) of object;
  TPushEvent = procedure(Sender: TObject; const From: string; Payload: TXMLTag) of object;
  TJidEvent = procedure(Sender: TObject; const JID, Info: string) of object;
  TTextEvent = procedure(Sender: TObject; const Text: string) of object;
  { Incoming iq get/set: return True when handled (and answered). }
  TIqHook = function(Tag: TXMLTag): Boolean of object;
  { Extra disco#info <feature/>s for this requester. }
  TFeatureQuery = function(const From: string): string of object;

  { One roster entry (RFC 6121 2.1.2). }
  TRosterItem = class
    JID, Name, Sub: string;      // Sub: none / to / from / both / remove
    Asked: Boolean;              // our subscription request is waiting for an answer
    Groups: TStringList;
    constructor Create;
    destructor Destroy; override;
  end;
  { Item is freed after the call. }
  TRosterItemEvent = procedure(Sender: TObject; Item: TRosterItem) of object;

  TPendingIq = class
    Id, Expect: string;          // expected 'from' (full JID), '' = own server
    Callback: TIqReplyEvent;
    Ctx: TObject;
    Deadline: TDateTime;
  end;

  TXmppLink = class
  private
    FX: TXmpp;
    FPending: TFPObjectList;
    FTimer: TTimer;
    FLoggedIn: Boolean;
    FOnLogin, FOnLogout: TNotifyEvent;
    FOnError, FOnLog: TTextEvent;
    FOnRoster: TRosterItemEvent;
    FOnPresence: TJidEvent;
    FOnPush: TPushEvent;
    FOnIq: TIqHook;
    FOnFeatures: TFeatureQuery;
    procedure DoLogin(Sender: TObject);
    procedure DoLogout(Sender: TObject);
    procedure DoError(Sender: TObject; ErrMsg: string);
    procedure ReadRoster(Q: TXMLTag);
    function FromOwnAccount(Tag: TXMLTag): Boolean;
    procedure DoStanza(Sender: TObject; Tag: TXMLTag; var Handled: Boolean);
    procedure DoTimer(Sender: TObject);
    procedure HandleIncomingIq(Tag: TXMLTag);
    function HandleReply(Tag: TXMLTag): Boolean;
    procedure Log(const S: string);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Connect(const JID, Password, CAFile: string);
    procedure Disconnect;
    function SendIQ(const ToJID, IqType, PayloadXML: string; Cb: TIqReplyEvent;
      Ctx: TObject = nil; TimeoutSec: Integer = 30): string;
    procedure SendRaw(const XML: string);
    procedure SendDirectedPresence(const ToJID: string);
    { Add a contact or change its name and groups (RFC 6121 2.3, 2.4). The
      list changes when the server's roster push arrives. }
    procedure SetContact(const JID, AName: string; Groups: TStrings; Cb: TIqReplyEvent);
    { Also ends the subscriptions in both directions (RFC 6121 2.5). }
    procedure RemoveContact(const JID: string; Cb: TIqReplyEvent);
    { Typ: subscribe / subscribed / unsubscribe / unsubscribed. }
    procedure SendSubscription(const JID, Typ: string);
    procedure Reply(Tag: TXMLTag; const Body: string);
    { AppXML: an optional application condition (SPEC 8). }
    procedure ReplyError(Tag: TXMLTag; const ErrType, Condition: string; const AppXML: string = '');
    function OwnJID: string;
    property LoggedIn: Boolean read FLoggedIn;
    property OnLogin: TNotifyEvent read FOnLogin write FOnLogin;
    property OnLogout: TNotifyEvent read FOnLogout write FOnLogout;
    property OnError: TTextEvent read FOnError write FOnError;
    property OnLog: TTextEvent read FOnLog write FOnLog;
    property OnRoster: TRosterItemEvent read FOnRoster write FOnRoster;
    property OnPresence: TJidEvent read FOnPresence write FOnPresence; // full JID, type
    property OnPush: TPushEvent read FOnPush write FOnPush;
    property OnIq: TIqHook read FOnIq write FOnIq;
    property OnFeatures: TFeatureQuery read FOnFeatures write FOnFeatures;
  end;

const
  STANZAS_NS = 'urn:ietf:params:xml:ns:xmpp-stanzas';
  CLIENT_FEATURES: array[0..5] of string = (
    'http://jabber.org/protocol/disco#info', RUI_NS, RUI_NS + '#canvas', 'urn:xmpp:ping',
    'jabber:x:data', 'urn:xmpp:bob');

function BareJID(const J: string): string;
function SameJID(const A, B: string): Boolean;
{ A bare JID that can be a contact: localpart@domain, nothing else. }
function ValidContactJID(const J: string): Boolean;
function TagNS(T: TXMLTag): string;
function FirstChildTag(T: TXMLTag): TXMLTag;

implementation

function BareJID(const J: string): string;
var
  P: Integer;
begin
  P := Pos('/', J);
  if P > 0 then Result := Copy(J, 1, P - 1) else Result := J;
end;

function SameJID(const A, B: string): Boolean;
begin
  // localpart and domain are case-insensitive, the resource is not
  Result := (LowerCase(BareJID(A)) = LowerCase(BareJID(B)))
    and (Copy(A, Length(BareJID(A)) + 1, MaxInt) = Copy(B, Length(BareJID(B)) + 1, MaxInt));
end;

function ValidContactJID(const J: string): Boolean;
var
  I, At: Integer;
begin
  Result := False;
  At := Pos('@', J);
  if (At < 2) or (At = Length(J)) or (Length(J) > 2047) then Exit;
  for I := 1 to Length(J) do
    if (J[I] <= ' ') or (J[I] in ['"', '&', '''', '/', ':', '<', '>', #127])
       or ((J[I] = '@') and (I <> At)) then Exit;
  Result := (J[At + 1] <> '.') and (J[Length(J)] <> '.');
end;

constructor TRosterItem.Create;
begin
  Groups := TStringList.Create;
end;

destructor TRosterItem.Destroy;
begin
  Groups.Free;
  inherited;
end;

function TagNS(T: TXMLTag): string;
begin
  Result := T.GetAttribute('xmlns');
end;

function FirstChildTag(T: TXMLTag): TXMLTag;
begin
  if T.ChildTags.Count > 0 then Result := T.ChildTags[0] else Result := nil;
end;

{ TXmppLink }

constructor TXmppLink.Create;
begin
  FPending := TFPObjectList.Create(True);
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 1000;
  FTimer.OnTimer := @DoTimer;
  FTimer.Enabled := True;
end;

destructor TXmppLink.Destroy;
begin
  FTimer.Free;
  if FX <> nil then
  begin
    FX.OnLogout := nil;
    FX.Free;
  end;
  FPending.Free;
  inherited;
end;

procedure TXmppLink.Log(const S: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, S);
end;

procedure TXmppLink.Connect(const JID, Password, CAFile: string);
var
  Domain: string;
begin
  if FX <> nil then Disconnect;
  Domain := Copy(BareJID(JID), Pos('@', JID) + 1, MaxInt);
  FX := TXmpp.Create;
  FX.JabberID := BareJID(JID);
  FX.Password := Password;
  if Pos('/', JID) > 0 then FX.Resource := Copy(JID, Pos('/', JID) + 1, MaxInt)
  else FX.Resource := 'xmpuhi';
  FX.Host := Domain;
  FX.Port := '5222';
  FX.VerifyCert := True;              // never off (RFC 6120 13.7.2)
  FX.CertCAFile := CAFile;
  FX.OnLogin := @DoLogin;
  FX.OnLogout := @DoLogout;
  FX.OnError := @DoError;
  FX.OnStanza := @DoStanza;
  Log('connecting ' + JID);
  FX.Login;
end;

procedure TXmppLink.Disconnect;
begin
  if FX = nil then Exit;
  FLoggedIn := False;
  FX.Logout;
end;

function TXmppLink.OwnJID: string;
begin
  if FX = nil then Result := '' else Result := FX.BoundJID;
end;

procedure TXmppLink.DoLogin(Sender: TObject);
begin
  FLoggedIn := True;
  Log('logged in as ' + OwnJID);
  if Assigned(FOnLogin) then FOnLogin(Self);
end;

procedure TXmppLink.DoLogout(Sender: TObject);
begin
  FLoggedIn := False;
  FPending.Clear;
  Log('disconnected');
  if Assigned(FOnLogout) then FOnLogout(Self);
end;

procedure TXmppLink.DoError(Sender: TObject; ErrMsg: string);
begin
  Log('error: ' + ErrMsg);
  if Assigned(FOnError) then FOnError(Self, ErrMsg);
end;

function TXmppLink.FromOwnAccount(Tag: TXMLTag): Boolean;
begin
  Result := (Tag.GetAttribute('from') = '')
    or SameJID(Tag.GetAttribute('from'), BareJID(OwnJID));
end;

procedure TXmppLink.ReadRoster(Q: TXMLTag);
var
  D: TXMLDocument;
  N, G: TDOMNode;
  E: TDOMElement;
  It: TRosterItem;
begin
  if not Assigned(FOnRoster) then Exit;
  try
    D := LoadXML(Q.XML);          // decoded names and every <group>
  except
    on X: Exception do
    begin
      Log('roster not read: ' + X.Message);
      Exit;
    end;
  end;
  try
    N := D.DocumentElement.FirstChild;
    while N <> nil do
    begin
      if (N.NodeType = ELEMENT_NODE) and (N.NodeName = 'item') then
      begin
        E := TDOMElement(N);
        It := TRosterItem.Create;
        try
          It.JID := UTF8Encode(E.GetAttribute('jid'));
          It.Name := UTF8Encode(E.GetAttribute('name'));
          It.Sub := UTF8Encode(E.GetAttribute('subscription'));
          if It.Sub = '' then It.Sub := 'none';
          It.Asked := E.GetAttribute('ask') = 'subscribe';
          G := E.FirstChild;
          while G <> nil do
          begin
            if (G.NodeType = ELEMENT_NODE) and (G.NodeName = 'group') then
              It.Groups.Add(UTF8Encode(G.TextContent));
            G := G.NextSibling;
          end;
          if It.JID <> '' then FOnRoster(Self, It);
        finally
          It.Free;
        end;
      end;
      N := N.NextSibling;
    end;
  finally
    D.Free;
  end;
end;

procedure TXmppLink.SetContact(const JID, AName: string; Groups: TStrings; Cb: TIqReplyEvent);
var
  X: string;
  I: Integer;
begin
  X := '<query xmlns="jabber:iq:roster"><item jid="' + XmlEscape(JID) + '"';
  if AName <> '' then X := X + ' name="' + XmlEscape(AName) + '"';
  X := X + '>';
  for I := 0 to Groups.Count - 1 do
    X := X + '<group>' + XmlEscape(Groups[I]) + '</group>';
  SendIQ(BareJID(OwnJID), 'set', X + '</item></query>', Cb);
end;

procedure TXmppLink.RemoveContact(const JID: string; Cb: TIqReplyEvent);
begin
  SendIQ(BareJID(OwnJID), 'set', '<query xmlns="jabber:iq:roster"><item jid="'
    + XmlEscape(JID) + '" subscription="remove"/></query>', Cb);
end;

procedure TXmppLink.SendSubscription(const JID, Typ: string);
begin
  SendRaw('<presence to="' + XmlEscape(BareJID(JID)) + '" type="' + Typ + '"/>');
end;

procedure TXmppLink.SendRaw(const XML: string);
begin
  if FX <> nil then FX.SendStanza(XML);
end;

procedure TXmppLink.SendDirectedPresence(const ToJID: string);
begin
  SendRaw('<presence to="' + XmlEscape(ToJID) + '"/>');
end;

function TXmppLink.SendIQ(const ToJID, IqType, PayloadXML: string; Cb: TIqReplyEvent;
  Ctx: TObject; TimeoutSec: Integer): string;
var
  P: TPendingIq;
begin
  Result := 'x' + FX.NewID;
  P := TPendingIq.Create;
  P.Id := Result;
  P.Expect := ToJID;
  P.Callback := Cb;
  P.Ctx := Ctx;
  P.Deadline := Now + TimeoutSec / SecsPerDay;
  FPending.Add(P);
  SendRaw('<iq type="' + IqType + '" id="' + Result + '" to="' + XmlEscape(ToJID) + '">'
    + PayloadXML + '</iq>');
end;

procedure TXmppLink.DoTimer(Sender: TObject);
var
  I: Integer;
  P: TPendingIq;
  Cb: TIqReplyEvent;
  Ctx: TObject;
  Exp: string;
begin
  for I := FPending.Count - 1 downto 0 do
  begin
    P := TPendingIq(FPending[I]);
    if Now > P.Deadline then
    begin
      Cb := P.Callback;
      Ctx := P.Ctx;
      Exp := P.Expect;
      FPending.Delete(I);
      if Assigned(Cb) then Cb(Self, 'timeout', Exp, nil, Ctx);
    end;
  end;
end;

function TXmppLink.HandleReply(Tag: TXMLTag): Boolean;
var
  I: Integer;
  P: TPendingIq;
  From, Typ: string;
  Payload: TXMLTag;
  Cb: TIqReplyEvent;
  Ctx: TObject;
begin
  Result := False;
  for I := 0 to FPending.Count - 1 do
  begin
    P := TPendingIq(FPending[I]);
    if P.Id <> Tag.GetAttribute('id') then Continue;
    Result := True;                       // our id: uxmpp must not see it
    From := Tag.GetAttribute('from');
    // SPEC 9.2: accept only from the JID the request went to
    // (no from = our own account answered, RFC 6120 8.1.2.1: roster changes)
    if not SameJID(From, P.Expect)
       and not ((From = '') and SameJID(P.Expect, BareJID(OwnJID))) then
    begin
      Log('dropped reply ' + P.Id + ' from ' + From + ' (expected ' + P.Expect + ')');
      Exit;
    end;
    Typ := Tag.GetAttribute('type');
    if Typ = 'error' then Payload := Tag.GetFirstTag('error')
    else Payload := FirstChildTag(Tag);
    Cb := P.Callback;
    Ctx := P.Ctx;
    FPending.Delete(I);
    if Assigned(Cb) then Cb(Self, Typ, From, Payload, Ctx);
    Exit;
  end;
end;

procedure TXmppLink.Reply(Tag: TXMLTag; const Body: string);
var
  S: string;
begin
  S := '<iq type="result" id="' + XmlEscape(Tag.GetAttribute('id')) + '"';
  if Tag.GetAttribute('from') <> '' then
    S := S + ' to="' + XmlEscape(Tag.GetAttribute('from')) + '"';
  SendRaw(S + '>' + Body + '</iq>');
end;

procedure TXmppLink.ReplyError(Tag: TXMLTag; const ErrType, Condition: string;
  const AppXML: string);
var
  S: string;
begin
  S := '<iq type="error" id="' + XmlEscape(Tag.GetAttribute('id')) + '"';
  if Tag.GetAttribute('from') <> '' then
    S := S + ' to="' + XmlEscape(Tag.GetAttribute('from')) + '"';
  SendRaw(S + '><error type="' + ErrType + '"><' + Condition + ' xmlns="'
    + STANZAS_NS + '"/>' + AppXML + '</error></iq>');
end;

procedure TXmppLink.HandleIncomingIq(Tag: TXMLTag);
var
  Q: TXMLTag;
  NS, From, Body: string;
  I: Integer;
begin
  Q := FirstChildTag(Tag);
  if Q = nil then
  begin
    ReplyError(Tag, 'modify', 'bad-request');
    Exit;
  end;
  NS := TagNS(Q);
  From := Tag.GetAttribute('from');
  if Assigned(FOnIq) and FOnIq(Tag) then Exit;      // the provider side (ruiprovider)
  if (Tag.GetAttribute('type') = 'get') and (Q.Name = 'query')
    and (NS = 'http://jabber.org/protocol/disco#info') and (Q.GetAttribute('node') = '') then
  begin
    Body := '<query xmlns="http://jabber.org/protocol/disco#info">'
      + '<identity category="client" type="pc" name="xmpuhi"/>';
    for I := Low(CLIENT_FEATURES) to High(CLIENT_FEATURES) do
      Body := Body + '<feature var="' + CLIENT_FEATURES[I] + '"/>';
    if Assigned(FOnFeatures) then Body := Body + FOnFeatures(From);
    Reply(Tag, Body + '</query>');
  end
  else if (Tag.GetAttribute('type') = 'get') and (Q.Name = 'ping') and (NS = 'urn:xmpp:ping') then
    Reply(Tag, '')
  else if (Tag.GetAttribute('type') = 'set') and (Q.Name = 'query') and (NS = 'jabber:iq:roster')
    and FromOwnAccount(Tag) then
  begin
    // roster push (RFC 6121 2.1.6): only from our own account
    ReadRoster(Q);
    Reply(Tag, '');
  end
  else
    ReplyError(Tag, 'cancel', 'service-unavailable');
end;

procedure TXmppLink.DoStanza(Sender: TObject; Tag: TXMLTag; var Handled: Boolean);
var
  Typ: string;
  I: Integer;
  C: TXMLTag;
begin
  if Tag.Name = 'iq' then
  begin
    Typ := Tag.GetAttribute('type');
    if (Typ = 'result') or (Typ = 'error') then
    begin
      Handled := HandleReply(Tag);
      // the roster uxmpp asks for at login; uxmpp still sees it (it ends the login)
      C := FirstChildTag(Tag);
      if not Handled and (Typ = 'result') and (C <> nil) and (TagNS(C) = 'jabber:iq:roster')
         and FromOwnAccount(Tag) then
        ReadRoster(C);
    end
    else if FLoggedIn then
    begin
      HandleIncomingIq(Tag);
      Handled := True;
    end;
  end
  else if Tag.Name = 'message' then
  begin
    for I := 0 to Tag.ChildTags.Count - 1 do
    begin
      C := Tag.ChildTags[I];
      if TagNS(C) = RUI_NS then
      begin
        Handled := True;
        if Assigned(FOnPush) then FOnPush(Self, Tag.GetAttribute('from'), C);
        Exit;
      end;
    end;
  end
  else if Tag.Name = 'presence' then
  begin
    Typ := Tag.GetAttribute('type');
    if Typ = '' then Typ := 'available';
    if Assigned(FOnPresence) then FOnPresence(Self, Tag.GetAttribute('from'), Typ);
  end;
end;

end.
