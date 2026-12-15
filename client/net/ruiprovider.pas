{ The client as a remote-UI provider (SPEC 4, 7, 10): serves the UI the user
  designed for a contact, to that contact only, and pushes every edit live.

  - Designs: one per contact (bare JID), saved as <ui> XML in
    <dir>/<own bare JID>/<contact>.xml. A file edited by hand is picked up
    within a second and pushed like an edit in the designer.
  - Authorization (SPEC 10.1): the requester's bare JID has a design AND a
    mutual subscription (asked through OnAllowed). Everyone else: forbidden.
  - Optional sets (SPEC 4.3): the UI uses <canvas>, so the viewer's full JID
    must advertise #canvas; get-ui waits for its disco#info first.
  - Sessions bound to the full JID, ids from /dev/urandom, events validated
    in SPEC 10.2 order, at most 10 sessions per contact, flood limit,
    30 minute idle timeout, ended on unavailable presence.
  - Edits are merged and pushed at most every 150 ms: a <patch> when only
    positions, sizes, texts, states or values changed, else a new <ui>.
  - The state of every open session is kept (what the viewer typed, ticked,
    dragged), so the designer can open it live (liveform) and work in it too:
    SetValue changes a field on the viewer's screen. When both change the same
    field, an event the viewer sent before seeing our change does not undo it.
  - Level 1 (XEP-0050): the same fields as an ad-hoc command. }
unit ruiprovider;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, contnrs, ExtCtrls, DOM, xmltag, xmpplink, ruimodel, ruiparser, ruidesign;

type
  TAllowQuery = function(const Bare: string): Boolean of object;

  TServeSession = class
  public
    Full, Bare, Id: string;
    Rev, Struct: Integer;
    Sent: TDesign;               // what the viewer has now
    Values: TStringList;         // current field values, where not the design's (var #1 value)
    Pend: TStringList;           // vars set on our side, pushed on the next tick
    SetRev: TStringList;         // var #1 rev of our last push of its value
    NoteText: string;            // <note> to add to the next patch
    LastUsed: TDateTime;
    EvStart: TDateTime;
    EvCount: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  TRuiProvider = class
  private
    FLink: TXmppLink;
    FDir: string;
    FDesigns: TStringList;       // bare -> TDesign (owned)
    FDisk: TStringList;          // bare -> file content we last read or wrote
    FSessions: TFPObjectList;
    FDirty: TStringList;         // bares to push to
    FToSave: TStringList;        // bares edited in the designer, saved on the next tick
    FFeat: TStringList;          // viewer full JID -> '1' (#canvas) / '0'
    FWaiting: TStringList;       // viewer full JID -> iq id (get-ui waiting for disco)
    FTimer: TTimer;
    FTick: Integer;
    FOnLog: TTextEvent;
    FOnChange: TNotifyEvent;
    FOnReload, FOnLive: TTextEvent;
    FAllowed: TAllowQuery;
    procedure Log(const S: string);
    procedure Notify;
    procedure Live(const Bare: string);
    procedure DoTimer(Sender: TObject);
    procedure Flush;
    procedure WatchFiles;
    procedure Sweep;
    function FileFor(const Bare: string): string;
    procedure Save(const Bare: string);
    function Allowed(const From: string): Boolean;
    function Find(const Id: string): TServeSession;
    procedure Drop(S: TServeSession);
    procedure Push(S: TServeSession; const Payload: string);
    procedure ServeUI(const Full, IqId: string);
    procedure ViewerInfo(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure HandleGetUI(Tag: TXMLTag; E: TDOMElement);
    procedure HandleEvent(Tag: TXMLTag; E: TDOMElement);
    procedure HandleClose(Tag: TXMLTag; E: TDOMElement);
    procedure HandleCommand(Tag: TXMLTag; E: TDOMElement);
    function FlushSession(S: TServeSession): Boolean;
    function ReadSubmit(E: TDOMElement; Into: TStrings): Boolean;
    function DescribeValues(Values: TStrings): string;
  public
    constructor Create(ALink: TXmppLink; const ADir: string);
    destructor Destroy; override;
    { Load every saved design for the logged-in account. }
    procedure Start;
    procedure Stop;
    function DesignFor(const Bare: string; AddIfNew: Boolean): TDesign;
    procedure RemoveDesign(const Bare: string);
    { The designer changed Bare's design: save it and push to open sessions. }
    procedure Changed(const Bare: string);
    function HandleIq(Tag: TXMLTag): Boolean;
    procedure Presence(const Full, Typ: string);
    function ViewerCount(const Bare: string): Integer;
    { End Bare's sessions (contact removed, subscription gone). The design stays. }
    procedure Revoke(const Bare: string);
    { Open sessions of Bare, oldest first: full JIDs. }
    procedure ListSessions(const Bare: string; Into: TStrings);
    function SessionOf(const Full: string): TServeSession;
    { The session as the viewer sees it now (<ui> XML). }
    function SessionXML(S: TServeSession): string;
    { Change a field in the viewer's open UI. False: not a valid value. }
    function SetValue(S: TServeSession; const AVar, AValue: string): Boolean;
    { Tell the viewer that a button was pressed on our side. }
    procedure Press(S: TServeSession; const Id: string);
    function ExtraFeatures(const From: string): string;
    property OnLog: TTextEvent read FOnLog write FOnLog;
    property OnChange: TNotifyEvent read FOnChange write FOnChange;
    { A design was replaced from disk (Text = bare JID): its editor must rebuild. }
    property OnReload: TTextEvent read FOnReload write FOnReload;
    { The state of a session of Text (bare JID) changed, or one opened or closed. }
    property OnLive: TTextEvent read FOnLive write FOnLive;
    property OnAllowed: TAllowQuery read FAllowed write FAllowed;
  end;

const
  CANVAS_FEATURE = RUI_NS + '#canvas';
  MAX_SESSIONS_PER_JID = 10;
  MAX_EVENTS_PER_SEC = 20;
  IDLE_MINUTES = 30;

function RandomSessionId: string;

implementation

const
  DISCO_INFO_NS = 'http://jabber.org/protocol/disco#info';
  DISCO_ITEMS_NS = 'http://jabber.org/protocol/disco#items';
  COMMANDS_NS = 'http://jabber.org/protocol/commands';

function RandomSessionId: string;
var
  F: TFileStream;
  B: array[0..7] of Byte;
  I: Integer;
begin
  // SPEC 10.3: unpredictable, >= 64 bits
  F := TFileStream.Create('/dev/urandom', fmOpenRead or fmShareDenyNone);
  try
    F.ReadBuffer(B, SizeOf(B));
  finally
    F.Free;
  end;
  Result := '';
  for I := 0 to High(B) do Result := Result + LowerCase(IntToHex(B[I], 2));
end;

function SafeName(const Bare: string): string;
var
  I: Integer;
begin
  Result := LowerCase(Bare);
  for I := 1 to Length(Result) do
    if not (Result[I] in ['a'..'z', '0'..'9', '@', '.', '_', '-']) then Result[I] := '_';
end;

function U8(const S: DOMString): string;
begin
  Result := UTF8Encode(S);
end;

function ReadFileText(const Fn: string): string;
var
  F: TFileStream;
begin
  Result := '';
  if not FileExists(Fn) then Exit;
  F := TFileStream.Create(Fn, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, F.Size);
    if F.Size > 0 then F.ReadBuffer(Result[1], F.Size);
  finally
    F.Free;
  end;
end;

procedure WriteFileText(const Fn, S: string);
var
  F: TFileStream;
begin
  F := TFileStream.Create(Fn, fmCreate);
  try
    if S <> '' then F.WriteBuffer(S[1], Length(S));
  finally
    F.Free;
  end;
end;

{ TServeSession }

constructor TServeSession.Create;
begin
  Sent := TDesign.Create;
  Values := TStringList.Create;
  Values.NameValueSeparator := #1;
  Pend := TStringList.Create;
  SetRev := TStringList.Create;
  SetRev.NameValueSeparator := #1;
  LastUsed := Now;
  EvStart := Now;
end;

destructor TServeSession.Destroy;
begin
  Sent.Free;
  Values.Free;
  Pend.Free;
  SetRev.Free;
  inherited;
end;

{ TRuiProvider }

constructor TRuiProvider.Create(ALink: TXmppLink; const ADir: string);
begin
  FLink := ALink;
  FDir := IncludeTrailingPathDelimiter(ADir);
  FDesigns := TStringList.Create;
  FDesigns.Sorted := True;
  FDesigns.OwnsObjects := True;
  FDisk := TStringList.Create;
  FDisk.NameValueSeparator := #1;
  FSessions := TFPObjectList.Create(True);
  FDirty := TStringList.Create;
  FDirty.Sorted := True;
  FDirty.Duplicates := dupIgnore;
  FToSave := TStringList.Create;
  FToSave.Sorted := True;
  FToSave.Duplicates := dupIgnore;
  FFeat := TStringList.Create;
  FFeat.NameValueSeparator := #1;          // a resource may contain '='
  FWaiting := TStringList.Create;
  FWaiting.NameValueSeparator := #1;
  FTimer := TTimer.Create(nil);
  FTimer.Interval := 150;
  FTimer.OnTimer := @DoTimer;
end;

destructor TRuiProvider.Destroy;
begin
  FTimer.Free;
  FSessions.Free;
  FDesigns.Free;
  FDisk.Free;
  FDirty.Free;
  FToSave.Free;
  FFeat.Free;
  FWaiting.Free;
  inherited;
end;

procedure TRuiProvider.Log(const S: string);
begin
  if Assigned(FOnLog) then FOnLog(Self, S);
end;

procedure TRuiProvider.Notify;
begin
  if Assigned(FOnChange) then FOnChange(Self);
end;

procedure TRuiProvider.Live(const Bare: string);
begin
  if Assigned(FOnLive) then FOnLive(Self, Bare);
end;

function TRuiProvider.FileFor(const Bare: string): string;
begin
  Result := FDir + SafeName(BareJID(FLink.OwnJID)) + PathDelim + SafeName(Bare) + '.xml';
end;

procedure TRuiProvider.Start;
begin
  FSessions.Clear;
  FDesigns.Clear;
  FDisk.Clear;
  FFeat.Clear;
  FWaiting.Clear;
  ForceDirectories(ExtractFilePath(FileFor('x')));
  WatchFiles;
  FTimer.Enabled := True;
  if FDesigns.Count > 0 then
    Log('serving ' + IntToStr(FDesigns.Count) + ' designed UI(s) from ' + ExtractFilePath(FileFor('x')));
end;

procedure TRuiProvider.Stop;
begin
  FTimer.Enabled := False;
  FSessions.Clear;
  Notify;
end;

function TRuiProvider.DesignFor(const Bare: string; AddIfNew: Boolean): TDesign;
var
  I: Integer;
begin
  I := FDesigns.IndexOf(LowerCase(Bare));
  if I >= 0 then Exit(TDesign(FDesigns.Objects[I]));
  Result := nil;
  if not AddIfNew then Exit;
  Result := TDesign.Create;
  FDesigns.AddObject(LowerCase(Bare), Result);
  Save(LowerCase(Bare));
end;

procedure TRuiProvider.Save(const Bare: string);
var
  S: string;
  D: TDesign;
begin
  D := DesignFor(Bare, False);
  if D = nil then Exit;
  S := D.ToXML(DESIGN_NODE, 'saved', 1, 1, nil);
  try
    ForceDirectories(ExtractFilePath(FileFor(Bare)));
    WriteFileText(FileFor(Bare), S);
    FDisk.Values[Bare] := S;     // our own write is not a change on disk
  except
    on E: Exception do Log('could not save the design: ' + E.Message);
  end;
end;

procedure TRuiProvider.Revoke(const Bare: string);
var
  I: Integer;
  S: TServeSession;
  Any: Boolean;
begin
  Any := False;
  for I := FSessions.Count - 1 downto 0 do
  begin
    S := TServeSession(FSessions[I]);
    if S.Bare = LowerCase(Bare) then
    begin
      Push(S, '<closed xmlns="' + RUI_NS + '" session="' + S.Id + '" reason="revoked"/>');
      FSessions.Delete(I);
      Any := True;
    end;
  end;
  if not Any then Exit;
  Log('ended the open UI of ' + LowerCase(Bare));
  Notify;
end;

procedure TRuiProvider.RemoveDesign(const Bare: string);
var
  I: Integer;
begin
  Revoke(Bare);
  I := FDesigns.IndexOf(LowerCase(Bare));
  if I >= 0 then FDesigns.Delete(I);
  DeleteFile(FileFor(Bare));
  I := FDisk.IndexOfName(LowerCase(Bare));
  if I >= 0 then FDisk.Delete(I);
  Notify;
end;

procedure TRuiProvider.Changed(const Bare: string);
begin
  // a drag calls this on every mouse move: save and push on the next tick
  FToSave.Add(LowerCase(Bare));
  FDirty.Add(LowerCase(Bare));
end;

function TRuiProvider.ViewerCount(const Bare: string): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FSessions.Count - 1 do
    if TServeSession(FSessions[I]).Bare = LowerCase(Bare) then Inc(Result);
end;

procedure TRuiProvider.ListSessions(const Bare: string; Into: TStrings);
var
  I: Integer;
begin
  Into.Clear;
  for I := 0 to FSessions.Count - 1 do
    if TServeSession(FSessions[I]).Bare = LowerCase(Bare) then
      Into.Add(TServeSession(FSessions[I]).Full);
end;

function TRuiProvider.SessionOf(const Full: string): TServeSession;
var
  I: Integer;
begin
  for I := 0 to FSessions.Count - 1 do
    if TServeSession(FSessions[I]).Full = Full then Exit(TServeSession(FSessions[I]));
  Result := nil;
end;

function TRuiProvider.SessionXML(S: TServeSession): string;
begin
  Result := S.Sent.ToXML(DESIGN_NODE, S.Id, S.Rev, S.Struct, S.Values);
end;

function TRuiProvider.SetValue(S: TServeSession; const AVar, AValue: string): Boolean;
var
  One: TStringList;
  BadVar, Reason: string;
begin
  One := TStringList.Create;
  One.NameValueSeparator := #1;
  try
    One.Add(AVar + #1 + AValue);
    Result := DesignCheckValues(S.Sent, One, BadVar, Reason);
  finally
    One.Free;
  end;
  if Result then
  begin
    PutValue(S.Values, AVar, AValue);
    if S.Pend.IndexOf(AVar) < 0 then S.Pend.Add(AVar);
    S.LastUsed := Now;
  end;
  Live(S.Bare);
end;

procedure TRuiProvider.Press(S: TServeSession; const Id: string);
var
  It: TDesignItem;
begin
  It := S.Sent.Find(Id);
  if It = nil then Exit;
  S.NoteText := BareJID(FLink.OwnJID) + ' pressed "' + It.Text + '"';
  S.LastUsed := Now;
  Log('you pressed ' + Id + ' in the UI of ' + S.Bare);
end;

function TRuiProvider.Allowed(const From: string): Boolean;
var
  Bare: string;
begin
  Bare := LowerCase(BareJID(From));
  Result := (DesignFor(Bare, False) <> nil) and Assigned(FAllowed) and FAllowed(Bare);
end;

function TRuiProvider.ExtraFeatures(const From: string): string;
begin
  // the provider features of SPEC 4.1 that a plain client does not list
  if Allowed(From) then Result := '<feature var="' + COMMANDS_NS + '"/>'
  else Result := '';
end;

function TRuiProvider.Find(const Id: string): TServeSession;
var
  I: Integer;
begin
  for I := 0 to FSessions.Count - 1 do
    if TServeSession(FSessions[I]).Id = Id then Exit(TServeSession(FSessions[I]));
  Result := nil;
end;

procedure TRuiProvider.Drop(S: TServeSession);
begin
  FSessions.Remove(S);
  Notify;
end;

procedure TRuiProvider.Push(S: TServeSession; const Payload: string);
begin
  // SPEC 7.4: headline + no-store, so a stale update is never delivered late
  FLink.SendRaw('<message type="headline" to="' + XmlEscape(S.Full) + '">' + Payload
    + '<no-store xmlns="urn:xmpp:hints"/></message>');
end;

{ ---- timer: pushes, files, idle sessions ------------------------------- }

procedure TRuiProvider.DoTimer(Sender: TObject);
begin
  Inc(FTick);
  Flush;
  if FTick mod 7 = 0 then WatchFiles;       // about once a second
  if FTick mod 400 = 0 then Sweep;          // about once a minute
end;

procedure TRuiProvider.Flush;
var
  I: Integer;
  Done: TStringList;
begin
  for I := 0 to FToSave.Count - 1 do Save(FToSave[I]);
  FToSave.Clear;
  Done := TStringList.Create;
  try
    for I := 0 to FSessions.Count - 1 do
      if FlushSession(TServeSession(FSessions[I])) then
        Done.Add(TServeSession(FSessions[I]).Bare);
    FDirty.Clear;
    for I := 0 to Done.Count - 1 do Live(Done[I]);   // after the loop: it calls back
  finally
    Done.Free;
  end;
end;

{ One push with everything that changed since the last tick. True if sent. }
function TRuiProvider.FlushSession(S: TServeSession): Boolean;
var
  I: Integer;
  D: TDesign;
  Ops: string;
  It, Old: TDesignItem;
  Dirty: Boolean;
begin
  Result := False;
  Dirty := FDirty.IndexOf(S.Bare) >= 0;
  if not Dirty and (S.Pend.Count = 0) and (S.NoteText = '') then Exit;
  D := DesignFor(S.Bare, False);
  if D = nil then Exit;
  Ops := '';
  if Dirty then
  begin
    // a value the designer set wins over what the viewer typed earlier
    for I := 0 to D.Count - 1 do
    begin
      It := D.Item(I);
      Old := S.Sent.Find(It.Id);
      if (Old = nil) or (Old.Value = It.Value) or not It.IsInput then Continue;
      if S.Values.IndexOfName(It.Id) >= 0 then
        S.Values.Delete(S.Values.IndexOfName(It.Id));
      PutValue(S.SetRev, It.Id, IntToStr(S.Rev + 1));
    end;
    CleanValues(D, S.Values);
    if not DesignDiff(S.Sent, D, Ops) then
    begin
      Inc(S.Rev);
      S.Struct := S.Rev;
      S.Sent.Assign(D);
      S.Pend.Clear;
      // what the viewer entered survives a structural change
      Push(S, SessionXML(S));
      Exit(True);
    end;
    S.Sent.Assign(D);
  end;
  for I := 0 to S.Pend.Count - 1 do
  begin
    It := S.Sent.Find(S.Pend[I]);
    if (It = nil) or (S.Values.IndexOfName(It.Id) < 0) then Continue;
    Ops := Ops + '<set var="' + XmlEscape(It.Id) + '">'
      + ValueXML(It, OverlayValue(S.Values, It.Id, '')) + '</set>';
    PutValue(S.SetRev, It.Id, IntToStr(S.Rev + 1));
  end;
  S.Pend.Clear;
  if S.NoteText <> '' then
    Ops := Ops + '<note type="info">' + XmlEscape(S.NoteText) + '</note>';
  S.NoteText := '';
  if Ops = '' then Exit;
  Inc(S.Rev);
  Push(S, '<patch xmlns="' + RUI_NS + '" session="' + S.Id + '" rev="' + IntToStr(S.Rev)
    + '">' + Ops + '</patch>');
  Result := True;
end;

procedure TRuiProvider.WatchFiles;
var
  Sr: TSearchRec;
  Dir, Bare, Text: string;
  Doc: TRuiDoc;
  D: TDesign;
  I: Integer;
begin
  Dir := ExtractFilePath(FileFor('x'));
  if FindFirst(Dir + '*.xml', faAnyFile, Sr) <> 0 then Exit;
  try
    repeat
      Bare := ChangeFileExt(Sr.Name, '');
      Text := ReadFileText(Dir + Sr.Name);
      if (FDisk.IndexOfName(Bare) >= 0) and (FDisk.Values[Bare] = Text) then Continue;
      FDisk.Values[Bare] := Text;
      try
        Doc := ParseUI(Text, [rfCanvas]);   // same checks as any viewer
        try
          D := DesignFromDoc(Doc);
        finally
          Doc.Free;
        end;
      except
        on E: Exception do
        begin
          Log('design ' + Sr.Name + ' not loaded: ' + E.Message);
          Continue;
        end;
      end;
      I := FDesigns.IndexOf(Bare);
      if I >= 0 then
      begin
        TDesign(FDesigns.Objects[I]).Assign(D);
        D.Free;
        if Assigned(FOnReload) then FOnReload(Self, Bare);
        Log('design for ' + Bare + ' changed on disk: pushing');
        FDirty.Add(Bare);
      end
      else
        FDesigns.AddObject(Bare, D);
      Notify;
    until FindNext(Sr) <> 0;
  finally
    FindClose(Sr);
  end;
end;

procedure TRuiProvider.Sweep;
var
  I: Integer;
  S: TServeSession;
begin
  for I := FSessions.Count - 1 downto 0 do
  begin
    S := TServeSession(FSessions[I]);
    if Now - S.LastUsed > IDLE_MINUTES / (24 * 60) then
    begin
      Push(S, '<closed xmlns="' + RUI_NS + '" session="' + S.Id + '" reason="timeout"/>');
      FSessions.Delete(I);
      Notify;
    end;
  end;
end;

procedure TRuiProvider.Presence(const Full, Typ: string);
var
  I: Integer;
  Gone: Boolean;
begin
  if Typ <> 'unavailable' then Exit;
  Gone := False;
  for I := FSessions.Count - 1 downto 0 do
    if TServeSession(FSessions[I]).Full = Full then
    begin
      FSessions.Delete(I);
      Gone := True;
    end;
  I := FFeat.IndexOfName(Full);
  if I >= 0 then FFeat.Delete(I);
  if Gone then
  begin
    Log(Full + ' went offline: session ended');
    Notify;
  end;
end;

{ ---- incoming iqs ------------------------------------------------------- }

function TRuiProvider.HandleIq(Tag: TXMLTag): Boolean;
var
  Q: TXMLTag;
  NS, From, Typ, Node, Body: string;
  D: TXMLDocument;
  E: TDOMElement;
begin
  Result := False;
  Q := FirstChildTag(Tag);
  if Q = nil then Exit;
  NS := TagNS(Q);
  From := Tag.GetAttribute('from');
  Typ := Tag.GetAttribute('type');
  Node := Q.GetAttribute('node');

  if (Q.Name = 'query') and (NS = DISCO_ITEMS_NS) and ((Node = RUI_NS) or (Node = COMMANDS_NS)) then
  begin
    // SPEC 4.2: only the contact the UI was made for sees it listed
    Body := '<query xmlns="' + DISCO_ITEMS_NS + '" node="' + XmlEscape(Node) + '">';
    if Allowed(From) then
      Body := Body + '<item jid="' + XmlEscape(FLink.OwnJID) + '" node="' + DESIGN_NODE
        + '" name="' + XmlEscape(DesignFor(BareJID(From), False).Title) + '"/>';
    FLink.Reply(Tag, Body + '</query>');
    Exit(True);
  end;
  if not ((NS = RUI_NS) or ((NS = COMMANDS_NS) and (Q.Name = 'command'))) then Exit;
  Result := True;
  // read our payload with the DOM: entities decoded, no DTDs (as for a <ui>)
  try
    D := LoadXML(Q.XML);
  except
    on X: Exception do
    begin
      FLink.ReplyError(Tag, 'modify', 'bad-request');
      Exit;
    end;
  end;
  try
    E := D.DocumentElement;
    if NS = COMMANDS_NS then HandleCommand(Tag, E)
    else if (Q.Name = 'get-ui') and (Typ = 'get') then HandleGetUI(Tag, E)
    else if (Q.Name = 'event') or (Q.Name = 'close') then
    begin
      if Typ <> 'set' then FLink.ReplyError(Tag, 'modify', 'bad-request')   // SPEC 10.2 step 1
      else if Q.Name = 'event' then HandleEvent(Tag, E)
      else HandleClose(Tag, E);
    end
    else
      FLink.ReplyError(Tag, 'cancel', 'feature-not-implemented');
  finally
    D.Free;
  end;
end;

procedure TRuiProvider.HandleGetUI(Tag: TXMLTag; E: TDOMElement);
var
  From, Node: string;
  I: Integer;
begin
  From := Tag.GetAttribute('from');
  if not Allowed(From) then
  begin
    FLink.ReplyError(Tag, 'auth', 'forbidden');
    Log('refused get-ui from ' + From + ' (no UI designed for this contact)');
    Exit;
  end;
  Node := U8(E.GetAttribute('node'));
  if (Node <> '') and (Node <> DESIGN_NODE) then
  begin
    FLink.ReplyError(Tag, 'cancel', 'item-not-found');
    Exit;
  end;
  // SPEC 4.3: <canvas> only to a client that advertised #canvas
  I := FFeat.IndexOfName(From);
  if I >= 0 then
  begin
    if FFeat.ValueFromIndex[I] = '1' then ServeUI(From, Tag.GetAttribute('id'))
    else FLink.ReplyError(Tag, 'cancel', 'feature-not-implemented');
    Exit;
  end;
  FWaiting.Values[From] := Tag.GetAttribute('id');
  FLink.SendIQ(From, 'get', '<query xmlns="' + DISCO_INFO_NS + '"/>', @ViewerInfo, nil, 15);
end;

procedure TRuiProvider.ViewerInfo(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  I: Integer;
  Has: Boolean;
  Id: string;
begin
  Has := False;
  if (IqType = 'result') and (Payload <> nil) then
    for I := 0 to Payload.ChildTags.Count - 1 do
      if (Payload.ChildTags[I].Name = 'feature')
         and (Payload.ChildTags[I].GetAttribute('var') = CANVAS_FEATURE) then Has := True;
  FFeat.Values[From] := BoolToStr(Has, '1', '0');
  I := FWaiting.IndexOfName(From);
  if I < 0 then Exit;
  Id := FWaiting.ValueFromIndex[I];
  FWaiting.Delete(I);
  if Has then ServeUI(From, Id)
  else
  begin
    Log(From + ' cannot show a canvas (no #canvas feature): offering Level 1 only');
    FLink.SendRaw('<iq type="error" id="' + XmlEscape(Id) + '" to="' + XmlEscape(From)
      + '"><error type="cancel"><feature-not-implemented xmlns="' + STANZAS_NS
      + '"/></error></iq>');
  end;
end;

procedure TRuiProvider.ServeUI(const Full, IqId: string);
var
  I: Integer;
  S: TServeSession;
  D: TDesign;
  Bare: string;
  Kept: TStringList;
begin
  Bare := LowerCase(BareJID(Full));
  D := DesignFor(Bare, False);
  if D = nil then Exit;
  Kept := TStringList.Create;
  // SPEC 7.1: a new get-ui from the same full JID replaces its session. The
  // values go over: a viewer that re-fetches a stale UI must not lose its input
  for I := FSessions.Count - 1 downto 0 do
    if TServeSession(FSessions[I]).Full = Full then
    begin
      Kept.Assign(TServeSession(FSessions[I]).Values);
      FSessions.Delete(I);
    end;
  if ViewerCount(Bare) >= MAX_SESSIONS_PER_JID then
  begin
    Kept.Free;
    FLink.SendRaw('<iq type="error" id="' + XmlEscape(IqId) + '" to="' + XmlEscape(Full)
      + '"><error type="wait"><resource-constraint xmlns="' + STANZAS_NS + '"/></error></iq>');
    Exit;
  end;
  S := TServeSession.Create;
  S.Full := Full;
  S.Bare := Bare;
  S.Id := RandomSessionId;
  S.Rev := 1;
  S.Struct := 1;
  S.Sent.Assign(D);
  for I := 0 to Kept.Count - 1 do S.Values.Add(Kept[I]);
  Kept.Free;
  CleanValues(D, S.Values);
  FSessions.Add(S);
  FLink.SendRaw('<iq type="result" id="' + XmlEscape(IqId) + '" to="' + XmlEscape(Full) + '">'
    + SessionXML(S) + '</iq>');
  Log(Full + ' opened the UI');
  Notify;
end;

function TRuiProvider.ReadSubmit(E: TDOMElement; Into: TStrings): Boolean;
var
  X, F, V: TDOMNode;
  Val: string;
  First: Boolean;
begin
  // <x type="submit"><field var><value/>...</field>...</x>; several values of
  // one field (text-multi) are joined with line feeds
  Result := True;
  X := E.FirstChild;
  while (X <> nil) and not ((X.NodeType = ELEMENT_NODE) and (U8(X.NodeName) = 'x')) do
    X := X.NextSibling;
  if X = nil then Exit;
  F := X.FirstChild;
  while F <> nil do
  begin
    if (F.NodeType = ELEMENT_NODE) and (U8(F.NodeName) = 'field') then
    begin
      Val := '';
      First := True;
      V := F.FirstChild;
      while V <> nil do
      begin
        if (V.NodeType = ELEMENT_NODE) and (U8(V.NodeName) = 'value') then
        begin
          if not First then Val := Val + #10;
          Val := Val + U8(V.TextContent);
          First := False;
        end;
        V := V.NextSibling;
      end;
      Into.Add(U8(TDOMElement(F).GetAttribute('var')) + #1 + Val);
      if Into.Count > 200 then Exit(False);
    end;
    F := F.NextSibling;
  end;
end;

function TRuiProvider.DescribeValues(Values: TStrings): string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to Values.Count - 1 do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + Values.Names[I] + '="'
      + StringReplace(Copy(Values.ValueFromIndex[I], 1, 40), #10, ' ', [rfReplaceAll]) + '"';
  end;
end;

procedure TRuiProvider.HandleEvent(Tag: TXMLTag; E: TDOMElement);
var
  S: TServeSession;
  From, Source, Name, BadVar, Reason: string;
  It: TDesignItem;
  Vals: TStringList;
  I, EvRev: Integer;
begin
  From := Tag.GetAttribute('from');
  S := Find(U8(E.GetAttribute('session')));
  if S = nil then
  begin
    FLink.ReplyError(Tag, 'cancel', 'item-not-found', '<unknown-session xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  if S.Full <> From then
  begin
    FLink.ReplyError(Tag, 'auth', 'forbidden', '<not-session-owner xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  if not Allowed(From) then
  begin
    FLink.ReplyError(Tag, 'auth', 'forbidden');
    Exit;
  end;
  if (Now - S.EvStart) * SecsPerDay >= 1 then
  begin
    S.EvStart := Now;
    S.EvCount := 0;
  end;
  Inc(S.EvCount);
  if S.EvCount > MAX_EVENTS_PER_SEC then
  begin
    FLink.ReplyError(Tag, 'wait', 'resource-constraint');
    Exit;
  end;
  EvRev := StrToIntDef(U8(E.GetAttribute('rev')), 0);
  if EvRev < S.Struct then
  begin
    FLink.ReplyError(Tag, 'cancel', 'conflict', '<stale-ui xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  Source := U8(E.GetAttribute('source'));
  Name := U8(E.GetAttribute('name'));
  It := S.Sent.Find(Source);
  if (It = nil) or (It.EventName = '') then
  begin
    FLink.ReplyError(Tag, 'modify', 'bad-request', '<unknown-widget xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  if Name <> It.EventName then
  begin
    FLink.ReplyError(Tag, 'modify', 'bad-request', '<bad-event xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  Vals := TStringList.Create;
  Vals.NameValueSeparator := #1;
  try
    if not ReadSubmit(E, Vals) then
    begin
      FLink.ReplyError(Tag, 'modify', 'bad-request');
      Exit;
    end;
    // SPEC 10.2: every value checked before any is kept
    if not DesignCheckValues(S.Sent, Vals, BadVar, Reason) then
    begin
      FLink.ReplyError(Tag, 'modify', 'not-acceptable', '<invalid-value xmlns="' + RUI_NS
        + '" var="' + XmlEscape(BadVar) + '" reason="' + Reason + '"/>');
      Exit;
    end;
    for I := 0 to Vals.Count - 1 do
    begin
      // set on our side after the viewer sent this: ours reaches them and stays
      if (S.Pend.IndexOf(Vals.Names[I]) >= 0)
         or (EvRev < StrToIntDef(OverlayValue(S.SetRev, Vals.Names[I], '0'), 0)) then Continue;
      PutValue(S.Values, Vals.Names[I], Vals.ValueFromIndex[I]);
    end;
    S.LastUsed := Now;
    FLink.Reply(Tag, '');
    if It.IsInput then            // sent on every keystroke: only what changed
      for I := Vals.Count - 1 downto 0 do
        if Vals.Names[I] <> Source then Vals.Delete(I);
    Log(BareJID(From) + ': ' + Name + ' on ' + Source + '   ' + DescribeValues(Vals));
    Live(S.Bare);
  finally
    Vals.Free;
  end;
end;

procedure TRuiProvider.HandleClose(Tag: TXMLTag; E: TDOMElement);
var
  S: TServeSession;
begin
  S := Find(U8(E.GetAttribute('session')));
  if S = nil then
  begin
    FLink.ReplyError(Tag, 'cancel', 'item-not-found', '<unknown-session xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  if S.Full <> Tag.GetAttribute('from') then
  begin
    FLink.ReplyError(Tag, 'auth', 'forbidden', '<not-session-owner xmlns="' + RUI_NS + '"/>');
    Exit;
  end;
  FLink.Reply(Tag, '');
  Log(S.Full + ' closed the UI');
  Drop(S);
end;

procedure TRuiProvider.HandleCommand(Tag: TXMLTag; E: TDOMElement);
var
  From, Action, Sid, BadVar, Reason: string;
  D: TDesign;
  Vals: TStringList;
begin
  // Level 1 (XEP-0050): one command, the design's fields as a data form
  From := Tag.GetAttribute('from');
  if Tag.GetAttribute('type') <> 'set' then
  begin
    FLink.ReplyError(Tag, 'modify', 'bad-request');
    Exit;
  end;
  if not Allowed(From) then
  begin
    FLink.ReplyError(Tag, 'auth', 'forbidden');
    Exit;
  end;
  if U8(E.GetAttribute('node')) <> DESIGN_NODE then
  begin
    FLink.ReplyError(Tag, 'cancel', 'item-not-found');
    Exit;
  end;
  D := DesignFor(BareJID(From), False);
  Action := U8(E.GetAttribute('action'));
  Sid := U8(E.GetAttribute('sessionid'));
  if Sid = '' then Sid := RandomSessionId;
  if Action = 'cancel' then
  begin
    FLink.Reply(Tag, '<command xmlns="' + COMMANDS_NS + '" node="' + DESIGN_NODE
      + '" sessionid="' + XmlEscape(Sid) + '" status="canceled"/>');
    Exit;
  end;
  Vals := TStringList.Create;
  Vals.NameValueSeparator := #1;
  try
    ReadSubmit(E, Vals);
    if Vals.Count = 0 then
    begin
      FLink.Reply(Tag, '<command xmlns="' + COMMANDS_NS + '" node="' + DESIGN_NODE
        + '" sessionid="' + XmlEscape(Sid) + '" status="executing"><actions execute="complete">'
        + '<complete/></actions>' + D.FormXML(nil) + '</command>');
      Exit;
    end;
    if not DesignCheckValues(D, Vals, BadVar, Reason) then
    begin
      FLink.ReplyError(Tag, 'modify', 'not-acceptable', '<invalid-value xmlns="' + RUI_NS
        + '" var="' + XmlEscape(BadVar) + '" reason="' + Reason + '"/>');
      Exit;
    end;
    FLink.Reply(Tag, '<command xmlns="' + COMMANDS_NS + '" node="' + DESIGN_NODE
      + '" sessionid="' + XmlEscape(Sid) + '" status="completed"><note type="info">Received</note></command>');
    Log(BareJID(From) + ' (Level 1) submitted   ' + DescribeValues(Vals));
  finally
    Vals.Free;
  end;
end;

end.
