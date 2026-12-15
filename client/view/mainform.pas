{ Main window: login, contacts (roster only, SPEC 9.2) with a badge for
  remote-UI providers, and the open UI. Built in code, no .lfm. }
unit mainform;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics, Dialogs, LCLType,
  base64, DOM, xmltag, xmpplink, ruimodel, ruiparser, ruisession, ruiimage, ruirenderer,
  ruidesign, ruiprovider, designform, liveform, contactform;

type
  TContact = class
    Bare, Sub, Full: string;     // Full: last available resource
    Probe: Integer;              // 0 unknown, 1 asking, 2 provider, 3 commands only, 4 none
    HasCmd: Boolean;             // lists XEP-0050 commands
    Nodes: TStringList;
    Name: string;                // the user's own name for the contact
    Groups: TStringList;
    Asked: Boolean;              // our request waits for the contact's answer
    constructor Create;
    destructor Destroy; override;
  end;

  TMainForm = class(TForm)
  private
    FLink: TXmppLink;
    FJid, FPass: TEdit;
    FConnect, FCloseUI, FDesignBtn, FLiveBtn: TButton;
    FAddBtn, FEditBtn, FRemoveBtn: TButton;
    FReqBar: TPanel;             // "X wants to add you"
    FReqLbl: TLabel;
    FRequests: TStringList;      // bare JIDs waiting for our answer
    FPace: TTimer;               // spaces out events while the user types or drags
    FLastEvent: QWord;
    FLiveJid, FLiveSet, FContactOp: string;   // --live, --live-set, --contact
    FLiveTick: Integer;
    FProvider: TRuiProvider;     // serves the UIs designed here (designform)
    FDesignJid: string;          // --design=JID: open the designer after login
    FDesignOpened: Boolean;
    FList: TListBox;
    FHeader: TLabel;
    FHost: TScrollBox;
    FStatus: TStatusBar;
    FLog: TMemo;
    FContacts: TStringList;      // bare -> TContact
    FSession: TRuiSession;
    FRenderer: TRuiRenderer;
    FWant: string;               // bare JID the user wants to open
    FImages: TStringList;        // cid -> TPicture (owned)
    FImgWait: TStringList;       // widget key -> cid
    FCAFile: string;
    // Level 1 (XEP-0050) fallback: the command's form drawn with default widgets
    FLevel1, FForceL1: Boolean;
    FCmdJid, FCmdNode, FCmdSid: string;
    // demo / test automation (command line): --account NAME --open JID
    // --event SRC:NAME --shot FILE (then quit)
    FAuto: TTimer;
    FTicks, FUiTick: Integer;
    FOpenJid, FOpenNode, FAutoEvent, FShot: string;
    FQuitAfter: Integer;
    FEventSent, FOpened: Boolean;
    procedure AutoTick(Sender: TObject);
    procedure SaveShot(const FileName: string; AForm: TCustomForm = nil);
    procedure ConnectClick(Sender: TObject);
    procedure LockLogin(Locked: Boolean);
    procedure CloseUIClick(Sender: TObject);
    procedure ListClick(Sender: TObject);
    procedure ListDraw(Control: TWinControl; Index: Integer; ARect: TRect; State: TOwnerDrawState);
    procedure LinkLogin(Sender: TObject);
    procedure LinkLogout(Sender: TObject);
    procedure LinkError(Sender: TObject; const AText: string);
    procedure LinkLog(Sender: TObject; const AText: string);
    procedure LinkRoster(Sender: TObject; Item: TRosterItem);
    procedure LinkPresence(Sender: TObject; const JID, Info: string);
    procedure LinkPush(Sender: TObject; const From: string; Payload: TXMLTag);
    procedure DiscoInfoReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure DiscoItemsReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure GetUIReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure EventReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure BobReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure CloseReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure RendererEvent(Sender: TObject; const Source, AName, Value: string; Merge: Boolean);
    procedure RendererImage(Sender: TObject; const Key, Src: string);
    function KeyFocused(const Key: string): Boolean;
    function Contact(const Bare: string; AddIfNew: Boolean): TContact;
    procedure Probe(C: TContact);
    procedure OpenUI(C: TContact);
    procedure RequestUI(const Full, Node: string);
    procedure ShowUI(Doc: TRuiDoc; const From: string);
    procedure ApplyPatchTag(Payload: TXMLTag);
    procedure SendNextEvent;
    procedure EndSession(const Why: string);
    procedure Note(const Kind, AText: string);
    procedure RefreshList;
    procedure LoadImage(const Key, Cid: string);
    procedure Level1Open(C: TContact);
    procedure CmdListReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure CmdReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure Level1Submit;
    procedure DesignClick(Sender: TObject);
    function OpenDesigner(const Bare: string): TDesignForm;
    function FindDesigner(const Bare: string): TDesignForm;
    function ContactAllowed(const Bare: string): Boolean;
    procedure ProviderLog(Sender: TObject; const AText: string);
    procedure ProviderChange(Sender: TObject);
    procedure ProviderReload(Sender: TObject; const AText: string);
    procedure ProviderLive(Sender: TObject; const AText: string);
    procedure LiveClick(Sender: TObject);
    function FindLive(const Bare: string): TLiveForm;
    procedure OpenLive(const Bare: string);
    procedure PaceTick(Sender: TObject);
    function Selected: TContact;
    procedure AddClick(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure AcceptClick(Sender: TObject);
    procedure DeclineClick(Sender: TObject);
    procedure AddContact(const Bare, AName: string; Groups: TStrings);
    procedure AnswerRequest(const Bare: string; Accept: Boolean);
    procedure SubscriptionIn(const Bare, Typ: string);
    procedure ShowRequests;
    procedure RosterReply(Sender: TObject; const IqType, From: string; Payload: TXMLTag; Ctx: TObject);
    procedure ScriptedContact;
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  Main: TMainForm;

implementation

const
  BOB_NS = 'urn:xmpp:bob';
  DISCO_INFO = 'http://jabber.org/protocol/disco#info';
  DISCO_ITEMS = 'http://jabber.org/protocol/disco#items';
  COMMANDS_NS = 'http://jabber.org/protocol/commands';
  EVENT_GAP_MS = 80;             // well under a provider's flood limit (20 per second)
  MAX_REQUESTS = 50;

{ helpers }

function EnvValue(const Key, Def: string): string;
var
  L: TStringList;
  Fn: string;
begin
  Result := GetEnvironmentVariable(Key);
  if Result <> '' then Exit;
  // the repo's .env (git-ignored, made by scripts/setup-wsl.sh): local test accounts only
  Fn := ExtractFilePath(ExpandFileName(ParamStr(0))) + '../.env';
  Result := Def;
  if not FileExists(Fn) then Exit;
  L := TStringList.Create;
  try
    L.LoadFromFile(Fn);
    if L.IndexOfName(Key) >= 0 then Result := Trim(L.Values[Key]);
  finally
    L.Free;
  end;
end;

function RuiFeatures: TRuiFeatures;
begin
  Result := [rfCanvas];          // as advertised in CLIENT_FEATURES (xmpplink)
end;

function ParseTag(Payload: TXMLTag; out D: TXMLDocument): TDOMElement;
var
  S: string;
begin
  S := Payload.XML;
  if Length(S) > MAX_UI_BYTES then raise ERuiReject.Create('payload larger than 64 KiB');
  D := LoadXML(S);
  Result := D.DocumentElement;
end;

function ErrorText(Payload: TXMLTag; out App: string): string;
var
  I: Integer;
  C: TXMLTag;
begin
  Result := '';
  App := '';
  if Payload = nil then Exit('no reply');
  for I := 0 to Payload.ChildTags.Count - 1 do
  begin
    C := Payload.ChildTags[I];
    if TagNS(C) = STANZAS_NS then
    begin
      if C.Name <> 'text' then Result := C.Name;
    end
    else if TagNS(C) = RUI_NS then
    begin
      App := C.Name;
      if C.GetAttribute('var') <> '' then
        App := App + ' ' + C.GetAttribute('var') + ': ' + C.GetAttribute('reason');
    end;
  end;
end;

{ TContact }

constructor TContact.Create;
begin
  Groups := TStringList.Create;
  Nodes := TStringList.Create;
end;

destructor TContact.Destroy;
begin
  Nodes.Free;
  Groups.Free;
  inherited;
end;

{ TMainForm }

constructor TMainForm.Create(TheOwner: TComponent);
var
  TopBar, LeftBar, Btns: TPanel;
  L: TLabel;
  Split: TSplitter;
begin
  inherited CreateNew(TheOwner);
  Caption := 'xmpuhi';
  Width := 1040;
  Height := 640;
  Position := poScreenCenter;
  FContacts := TStringList.Create;
  FContacts.Sorted := True;
  FContacts.OwnsObjects := True;
  FImages := TStringList.Create;
  FImages.OwnsObjects := True;
  FImgWait := TStringList.Create;
  FCAFile := GetEnvironmentVariable('XMPUHI_CA_FILE');

  TopBar := TPanel.Create(Self);
  TopBar.Parent := Self;
  TopBar.Align := alTop;
  TopBar.Height := 40;
  TopBar.BevelOuter := bvNone;
  TopBar.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  TopBar.ChildSizing.ControlsPerLine := 7;
  TopBar.ChildSizing.LeftRightSpacing := 8;
  TopBar.ChildSizing.TopBottomSpacing := 6;
  TopBar.ChildSizing.HorizontalSpacing := 6;
  L := TLabel.Create(Self);
  L.Parent := TopBar;
  L.Caption := 'JID';
  FJid := TEdit.Create(Self);
  FJid.Parent := TopBar;
  FJid.Constraints.MinWidth := 190;
  FJid.Text := GetEnvironmentVariable('XMPUHI_JID');
  if FJid.Text = '' then FJid.Text := 'alice@localhost';
  FPass := TEdit.Create(Self);
  FPass.Parent := TopBar;
  FPass.Constraints.MinWidth := 130;
  FPass.PasswordChar := '*';
  FPass.TextHint := 'password';
  FConnect := TButton.Create(Self);
  FConnect.Parent := TopBar;
  FConnect.Caption := 'Connect';
  FConnect.OnClick := @ConnectClick;
  FCloseUI := TButton.Create(Self);
  FCloseUI.Parent := TopBar;
  FCloseUI.Caption := 'Close UI';
  FCloseUI.Enabled := False;
  FCloseUI.OnClick := @CloseUIClick;
  FDesignBtn := TButton.Create(Self);
  FDesignBtn.Parent := TopBar;
  FDesignBtn.Caption := 'Design UI for contact...';
  FDesignBtn.Enabled := False;
  FDesignBtn.OnClick := @DesignClick;
  FLiveBtn := TButton.Create(Self);
  FLiveBtn.Parent := TopBar;
  FLiveBtn.Caption := 'Live view';
  FLiveBtn.Hint := 'See and use the UI you designed as the contact has it open now';
  FLiveBtn.ShowHint := True;
  FLiveBtn.Enabled := False;
  FLiveBtn.OnClick := @LiveClick;

  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.SimplePanel := True;

  FLog := TMemo.Create(Self);
  FLog.Parent := Self;
  FLog.Align := alBottom;
  FLog.Height := 110;
  FLog.ReadOnly := True;
  FLog.ScrollBars := ssAutoVertical;
  FLog.Font.Name := 'Monospace';
  FLog.Font.Size := 8;

  LeftBar := TPanel.Create(Self);
  LeftBar.Parent := Self;
  LeftBar.Align := alLeft;
  LeftBar.Width := 240;
  LeftBar.BevelOuter := bvNone;
  L := TLabel.Create(Self);
  L.Parent := LeftBar;
  L.Align := alTop;
  L.Caption := ' Contacts';
  L.Font.Style := [fsBold];
  Btns := TPanel.Create(Self);
  Btns.Parent := LeftBar;
  Btns.Align := alBottom;
  Btns.AutoSize := True;
  Btns.BevelOuter := bvNone;
  Btns.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Btns.ChildSizing.ControlsPerLine := 3;
  Btns.ChildSizing.LeftRightSpacing := 4;
  Btns.ChildSizing.TopBottomSpacing := 4;
  Btns.ChildSizing.HorizontalSpacing := 4;
  Btns.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  FAddBtn := TButton.Create(Self);
  FAddBtn.Parent := Btns;
  FAddBtn.Caption := 'Add...';
  FAddBtn.Enabled := False;
  FAddBtn.OnClick := @AddClick;
  FEditBtn := TButton.Create(Self);
  FEditBtn.Parent := Btns;
  FEditBtn.Caption := 'Edit...';
  FEditBtn.Enabled := False;
  FEditBtn.OnClick := @EditClick;
  FRemoveBtn := TButton.Create(Self);
  FRemoveBtn.Parent := Btns;
  FRemoveBtn.Caption := 'Remove';
  FRemoveBtn.Enabled := False;
  FRemoveBtn.OnClick := @RemoveClick;

  FRequests := TStringList.Create;
  FReqBar := TPanel.Create(Self);
  FReqBar.Parent := LeftBar;
  FReqBar.Align := alBottom;
  FReqBar.Height := 84;
  FReqBar.BevelOuter := bvNone;
  FReqBar.Color := $00C8F0FF;
  FReqBar.Visible := False;
  Btns := TPanel.Create(Self);
  Btns.Parent := FReqBar;
  Btns.Align := alBottom;
  Btns.AutoSize := True;
  Btns.BevelOuter := bvNone;
  Btns.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Btns.ChildSizing.ControlsPerLine := 2;
  Btns.ChildSizing.LeftRightSpacing := 4;
  Btns.ChildSizing.TopBottomSpacing := 4;
  Btns.ChildSizing.HorizontalSpacing := 4;
  Btns.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  with TButton.Create(Self) do
  begin
    Parent := Btns;
    Caption := 'Accept';
    OnClick := @AcceptClick;
  end;
  with TButton.Create(Self) do
  begin
    Parent := Btns;
    Caption := 'Decline';
    OnClick := @DeclineClick;
  end;
  FReqLbl := TLabel.Create(Self);
  FReqLbl.Parent := FReqBar;
  FReqLbl.Align := alClient;
  FReqLbl.BorderSpacing.Around := 4;
  FReqLbl.ShowAccelChar := False;
  FReqLbl.WordWrap := True;

  FPace := TTimer.Create(Self);
  FPace.Enabled := False;
  FPace.Interval := EVENT_GAP_MS;
  FPace.OnTimer := @PaceTick;

  FList := TListBox.Create(Self);
  FList.Parent := LeftBar;
  FList.Align := alClient;
  FList.Style := lbOwnerDrawFixed;
  FList.ItemHeight := 28;
  FList.OnDrawItem := @ListDraw;
  FList.OnClick := @ListClick;

  Split := TSplitter.Create(Self);
  Split.Parent := Self;
  Split.Align := alLeft;
  Split.Left := LeftBar.Width + 1;

  FHeader := TLabel.Create(Self);
  FHeader.Parent := Self;
  FHeader.Align := alTop;
  FHeader.ShowAccelChar := False;
  FHeader.Caption := '  Pick a contact with a UI badge';
  FHeader.Top := TopBar.Height + 1;

  FHost := TScrollBox.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.HorzScrollBar.Visible := False;
  FRenderer := TRuiRenderer.Create(FHost);
  FRenderer.OnEvent := @RendererEvent;
  FRenderer.OnImage := @RendererImage;

  FLink := TXmppLink.Create;
  FLink.OnLogin := @LinkLogin;
  FLink.OnLogout := @LinkLogout;
  FLink.OnError := @LinkError;
  FLink.OnLog := @LinkLog;
  FLink.OnRoster := @LinkRoster;
  FLink.OnPresence := @LinkPresence;
  FLink.OnPush := @LinkPush;
  FProvider := TRuiProvider.Create(FLink, EnvValue('XMPUHI_DESIGN_DIR',
    GetAppConfigDir(False) + 'designs'));
  FProvider.OnAllowed := @ContactAllowed;
  FProvider.OnLog := @ProviderLog;
  FProvider.OnChange := @ProviderChange;
  FProvider.OnReload := @ProviderReload;
  FProvider.OnLive := @ProviderLive;
  FLink.OnIq := @FProvider.HandleIq;
  FLink.OnFeatures := @FProvider.ExtraFeatures;
  FDesignJid := LowerCase(Application.GetOptionValue('design'));
  FLiveJid := LowerCase(Application.GetOptionValue('live'));
  FLiveSet := Application.GetOptionValue('live-set');
  FContactOp := Application.GetOptionValue('contact');
  FLiveTick := -1;

  FOpenJid := LowerCase(Application.GetOptionValue('open'));
  FAutoEvent := Application.GetOptionValue('event');
  FShot := Application.GetOptionValue('shot');
  FOpenNode := Application.GetOptionValue('node');
  FForceL1 := Application.HasOption('level1');
  FQuitAfter := StrToIntDef(Application.GetOptionValue('quit-after'), 0) * 4;
  if Application.HasOption('account') then
  begin
    FJid.Text := Application.GetOptionValue('account') + '@' + EnvValue('XMPUHI_HOST', 'localhost');
    FPass.Text := EnvValue('XMPUHI_' + UpperCase(Application.GetOptionValue('account')) + '_PASSWORD', '');
    LockLogin(True);             // AutoTick connects in a moment
  end;
  FUiTick := -1;
  FAuto := TTimer.Create(Self);
  FAuto.Interval := 250;
  FAuto.OnTimer := @AutoTick;
  FAuto.Enabled := Application.HasOption('account');
end;

destructor TMainForm.Destroy;
var
  I: Integer;
begin
  // these use FProvider until they are gone
  for I := ComponentCount - 1 downto 0 do
    if (Components[I] is TLiveForm) or (Components[I] is TDesignForm) then Components[I].Free;
  FRenderer.Free;
  FSession.Free;
  FLink.OnIq := nil;
  FLink.OnFeatures := nil;
  FProvider.Free;
  FLink.Free;
  FContacts.Free;
  FImages.Free;
  FImgWait.Free;
  FRequests.Free;
  inherited;
end;

procedure TMainForm.LinkLog(Sender: TObject; const AText: string);
begin
  FLog.Lines.Add(FormatDateTime('hh:nn:ss ', Now) + AText);
  if FAuto <> nil then
  begin
    WriteLn('LOG ', AText);     // scripted runs: tests read stdout
    Flush(Output);
  end;
end;

procedure TMainForm.Note(const Kind, AText: string);
begin
  FStatus.SimpleText := '[' + Kind + '] ' + AText;
  LinkLog(Self, Kind + ': ' + AText);
end;

procedure TMainForm.LockLogin(Locked: Boolean);
begin
  // the new window has the focus: a stray key must not change the address
  FJid.Enabled := not Locked;
  FPass.Enabled := not Locked;
end;

procedure TMainForm.ConnectClick(Sender: TObject);
begin
  if FLink.LoggedIn then
  begin
    EndSession('');
    FLink.Disconnect;
    Exit;
  end;
  FContacts.Clear;
  RefreshList;
  FConnect.Enabled := False;
  LockLogin(True);
  FLink.Connect(Trim(FJid.Text), FPass.Text, FCAFile);
end;

procedure TMainForm.AutoTick(Sender: TObject);
var
  C: TContact;
  P: Integer;
begin
  Inc(FTicks);
  if FTicks = 1 then ConnectClick(Self);
  if (FOpenJid <> '') and FLink.LoggedIn and (FSession = nil) then
  begin
    C := Contact(FOpenJid, False);
    if (C <> nil) and (C.Probe = 2) and (C.Nodes.Count > 0) and not FOpened then
    begin
      FOpened := True;                     // once: a rejected UI leaves no session
      FWant := C.Bare;
      OpenUI(C);
    end
    else if (C <> nil) and (C.Full = '') and (FTicks mod 20 = 0) then
      FLink.SendDirectedPresence(C.Bare);
  end;
  if (FDesignJid <> '') and FLink.LoggedIn and not FDesignOpened
     and (Contact(FDesignJid, False) <> nil) then
  begin
    FDesignOpened := True;
    FUiTick := FTicks;
    OpenDesigner(FDesignJid);
  end;
  if (FDesignJid <> '') and FDesignOpened and (FShot <> '') and (FTicks - FUiTick >= 12) then
  begin
    if FindDesigner(FDesignJid) <> nil then SaveShot(FShot, FindDesigner(FDesignJid));
    FAuto.Enabled := False;
    Application.Terminate;
    Exit;
  end;
  if FLink.LoggedIn and (FContactOp <> '') then ScriptedContact;
  if (FLiveJid <> '') and FLink.LoggedIn and (FProvider.ViewerCount(FLiveJid) > 0) then
  begin
    if FLiveTick < 0 then
    begin
      FLiveTick := FTicks;
      OpenLive(FLiveJid);
      ProviderLive(Self, FLiveJid);          // log what it shows
    end;
    P := Pos(':', FLiveSet);
    if (P > 0) and (FTicks - FLiveTick >= 8) and (FindLive(FLiveJid) <> nil) then
    begin
      FindLive(FLiveJid).SetField(Copy(FLiveSet, 1, P - 1), Copy(FLiveSet, P + 1, MaxInt));
      FLiveSet := '';
    end;
    if (FShot <> '') and (FTicks - FLiveTick >= 20) and (FindLive(FLiveJid) <> nil) then
    begin
      SaveShot(FShot, FindLive(FLiveJid));
      FShot := '';
    end;
  end;
  if (FSession <> nil) and (FUiTick < 0) then FUiTick := FTicks;
  P := Pos(':', FAutoEvent);
  if (FSession <> nil) and (FAutoEvent <> '') and not FEventSent and (FTicks - FUiTick >= 8) then
  begin
    FEventSent := True;
    Note('info', 'scripted event ' + FAutoEvent);
    RendererEvent(Self, Copy(FAutoEvent, 1, P - 1), Copy(FAutoEvent, P + 1, MaxInt), '', False);
  end;
  if (FShot <> '') and (FSession <> nil) and (FTicks - FUiTick >= 20) then
  begin
    SaveShot(FShot);
    FAuto.Enabled := False;
    Application.Terminate;
  end;
  if (FQuitAfter > 0) and (FTicks >= FQuitAfter) then
  begin
    if FShot <> '' then SaveShot(FShot);
    LinkLog(Self, 'quit');
    Application.Terminate;
    Exit;
  end;
  // safety net for scripted runs only (screenshot / scripted event without
  // --quit-after); a plain --account login is interactive and stays open
  if (FTicks > 240) and (FQuitAfter = 0) and ((FShot <> '') or (FAutoEvent <> '')) then
  begin
    Note('error', 'automation timed out');
    if FShot <> '' then SaveShot(FShot);
    Application.Terminate;
  end;
end;

procedure TMainForm.SaveShot(const FileName: string; AForm: TCustomForm);
var
  Bmp: TBitmap;
  Png: TPortableNetworkGraphic;
begin
  if AForm = nil then AForm := Self;
  Bmp := AForm.GetFormImage;
  Png := TPortableNetworkGraphic.Create;
  try
    Png.Assign(Bmp);
    Png.SaveToFile(FileName);
    LinkLog(Self, 'screenshot ' + FileName);
  finally
    Png.Free;
    Bmp.Free;
  end;
end;

procedure TMainForm.LinkLogin(Sender: TObject);
begin
  FConnect.Enabled := True;
  FConnect.Caption := 'Disconnect';
  FDesignBtn.Enabled := True;
  FLiveBtn.Enabled := True;
  FAddBtn.Enabled := True;
  FEditBtn.Enabled := True;
  FRemoveBtn.Enabled := True;
  Note('info', 'logged in as ' + FLink.OwnJID + ' (TLS, certificate verified)');
  FProvider.Start;
end;

procedure TMainForm.LinkLogout(Sender: TObject);
begin
  FConnect.Enabled := True;
  FConnect.Caption := 'Connect';
  LockLogin(False);
  FDesignBtn.Enabled := False;
  FLiveBtn.Enabled := False;
  FAddBtn.Enabled := False;
  FEditBtn.Enabled := False;
  FRemoveBtn.Enabled := False;
  FRequests.Clear;
  ShowRequests;
  FProvider.Stop;
  EndSession('');
  FContacts.Clear;
  RefreshList;
  Note('info', 'disconnected');
end;

procedure TMainForm.LinkError(Sender: TObject; const AText: string);
begin
  FConnect.Enabled := True;
  if not FLink.LoggedIn then LockLogin(False);
  Note('error', AText);
end;

function TMainForm.Contact(const Bare: string; AddIfNew: Boolean): TContact;
var
  I: Integer;
begin
  I := FContacts.IndexOf(LowerCase(Bare));
  if I >= 0 then Exit(TContact(FContacts.Objects[I]));
  Result := nil;
  if not AddIfNew then Exit;
  Result := TContact.Create;
  Result.Bare := LowerCase(Bare);
  FContacts.AddObject(Result.Bare, Result);
end;

procedure TMainForm.LinkRoster(Sender: TObject; Item: TRosterItem);
var
  C: TContact;
  Bare: string;
  WasBoth: Boolean;
begin
  Bare := LowerCase(Item.JID);
  C := Contact(Bare, False);
  WasBoth := (C <> nil) and (C.Sub = 'both');
  // SPEC 10.1: no mutual subscription any more, no UI
  if WasBoth and (Item.Sub <> 'both') then FProvider.Revoke(Bare);
  if Item.Sub = 'remove' then
  begin
    if C = nil then Exit;
    // SPEC 9.2: UIs only from contacts
    if (FSession <> nil) and (LowerCase(BareJID(FSession.Provider)) = Bare) then
      EndSession('contact removed');
    if FWant = Bare then FWant := '';
    FContacts.Delete(FContacts.IndexOf(Bare));
    Note('info', 'contact ' + Bare + ' removed');
  end
  else
  begin
    if (C = nil) and FLink.LoggedIn then Note('info', 'contact ' + Bare + ' added');
    C := Contact(Bare, True);
    C.Sub := Item.Sub;
    C.Name := Item.Name;
    C.Asked := Item.Asked;
    C.Groups.Assign(Item.Groups);
    if (C.Sub = 'both') and not WasBoth and FLink.LoggedIn then
    begin
      Note('info', Bare + ' and you are now contacts of each other');
      if C.Full <> '' then Probe(C);       // may offer us a UI now
    end;
  end;
  RefreshList;
end;

procedure TMainForm.LinkPresence(Sender: TObject; const JID, Info: string);
var
  C: TContact;
begin
  if (Info = 'subscribe') or (Info = 'subscribed') or (Info = 'unsubscribe')
     or (Info = 'unsubscribed') then
  begin
    SubscriptionIn(LowerCase(BareJID(JID)), Info);
    Exit;
  end;
  FProvider.Presence(JID, Info);              // a viewer going offline ends its session
  C := Contact(BareJID(JID), False);
  if C = nil then Exit;                       // not in the roster: ignored (SPEC 9.2)
  if Pos('/', JID) = 0 then Exit;
  if Info = 'available' then
  begin
    if C.Full <> JID then
    begin
      C.Full := JID;
      C.Probe := 0;
    end;
    if C.Probe = 0 then Probe(C);
  end
  else if (Info = 'unavailable') and (C.Full = JID) then
  begin
    C.Full := '';
    C.Probe := 0;
    if (FSession <> nil) and SameJID(FSession.Provider, JID) then
      EndSession('provider went offline');
  end;
  RefreshList;
end;

procedure TMainForm.Probe(C: TContact);
begin
  C.Probe := 1;
  FLink.SendIQ(C.Full, 'get', '<query xmlns="' + DISCO_INFO + '"/>', @DiscoInfoReply, C);
end;

procedure TMainForm.DiscoInfoReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  C: TContact;
  I: Integer;
  HasUI, HasCmd: Boolean;
  F: TXMLTag;
begin
  C := TContact(Ctx);
  if FContacts.IndexOfObject(C) < 0 then Exit;
  HasUI := False;
  HasCmd := False;
  if (IqType = 'result') and (Payload <> nil) then
    for I := 0 to Payload.ChildTags.Count - 1 do
    begin
      F := Payload.ChildTags[I];
      if F.Name = 'feature' then
      begin
        if F.GetAttribute('var') = RUI_NS then HasUI := True;
        if F.GetAttribute('var') = COMMANDS_NS then HasCmd := True;
      end;
    end;
  C.HasCmd := HasCmd;
  if HasUI then
  begin
    C.Probe := 2;
    FLink.SendIQ(C.Full, 'get', '<query xmlns="' + DISCO_ITEMS + '" node="' + RUI_NS + '"/>',
      @DiscoItemsReply, C);
  end
  else if HasCmd then C.Probe := 3
  else C.Probe := 4;
  RefreshList;
  if (FWant = C.Bare) and (C.Probe >= 3) then OpenUI(C);
end;

procedure TMainForm.DiscoItemsReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  C: TContact;
  I: Integer;
begin
  C := TContact(Ctx);
  if FContacts.IndexOfObject(C) < 0 then Exit;
  C.Nodes.Clear;
  if (IqType = 'result') and (Payload <> nil) then
    for I := 0 to Payload.ChildTags.Count - 1 do
      if Payload.ChildTags[I].GetAttribute('node') <> '' then
        C.Nodes.Add(Payload.ChildTags[I].GetAttribute('node'));
  // every xmpuhi client lists the remote-UI feature; only one that offers a
  // UI to us is a provider (e.g. a contact who designed a UI for us)
  if C.Nodes.Count = 0 then
  begin
    if C.HasCmd then C.Probe := 3 else C.Probe := 4;
  end;
  RefreshList;
  if FWant = C.Bare then OpenUI(C);
end;

procedure TMainForm.RefreshList;
var
  Sel: string;
  I: Integer;
begin
  Sel := '';
  if FList.ItemIndex >= 0 then Sel := FList.Items[FList.ItemIndex];
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for I := 0 to FContacts.Count - 1 do
      FList.Items.AddObject(FContacts[I], FContacts.Objects[I]);
  finally
    FList.Items.EndUpdate;
  end;
  FList.ItemIndex := FList.Items.IndexOf(Sel);
end;

procedure TMainForm.ListDraw(Control: TWinControl; Index: Integer; ARect: TRect;
  State: TOwnerDrawState);
var
  C: TContact;
  Cv: TCanvas;
  Badge: string;
  R: TRect;
  W: Integer;
begin
  Cv := FList.Canvas;
  C := TContact(FList.Items.Objects[Index]);
  Cv.FillRect(ARect);
  if C.Full <> '' then Cv.Font.Color := clDefault else Cv.Font.Color := clGray;
  if C.Name = '' then Cv.TextOut(ARect.Left + 8, ARect.Top + 6, C.Bare)
  else
  begin
    Cv.TextOut(ARect.Left + 8, ARect.Top + 6, C.Name);
    W := Cv.TextWidth(C.Name);
    if not (odSelected in State) then Cv.Font.Color := clGray;
    Cv.TextOut(ARect.Left + 16 + W, ARect.Top + 6, C.Bare);
  end;
  case C.Probe of
    1: Badge := '...';
    2: Badge := 'UI';
    3: Badge := 'cmd';
  else
    Badge := '';
  end;
  if (Badge = '') and C.Asked then Badge := 'asked';      // waiting for their answer
  if Badge <> '' then
  begin
    R := Rect(ARect.Right - 44, ARect.Top + 4, ARect.Right - 6, ARect.Bottom - 4);
    if C.Probe = 2 then Cv.Brush.Color := $00C08040 else Cv.Brush.Color := clSilver;
    Cv.FillRect(R);
    Cv.Font.Color := clWhite;
    Cv.TextOut(R.Left + 6, R.Top + 2, Badge);
    Cv.Brush.Color := clWindow;
  end;
end;

procedure TMainForm.ListClick(Sender: TObject);
var
  C: TContact;
begin
  if FList.ItemIndex < 0 then Exit;
  C := TContact(FList.Items.Objects[FList.ItemIndex]);
  FWant := C.Bare;
  if C.Full = '' then
  begin
    // SPEC 7.1: directed presence; the provider answers with its full JID
    Note('info', 'asking ' + C.Bare + ' for its presence...');
    FLink.SendDirectedPresence(C.Bare);
    Exit;
  end;
  // 4 = nothing offered when last asked: ask again, a UI may have been made since
  if (C.Probe = 0) or (C.Probe = 4) then Probe(C)
  else if C.Probe >= 2 then OpenUI(C);
end;

procedure TMainForm.OpenUI(C: TContact);
var
  Node: string;
begin
  FWant := '';
  case C.Probe of
    2: if FForceL1 then Level1Open(C)
       else
       begin
         if C.Nodes.Count > 0 then Node := C.Nodes[0] else Node := '';
         if FOpenNode <> '' then Node := FOpenNode;
         FLink.SendDirectedPresence(C.Full);
         RequestUI(C.Full, Node);
       end;
    3: Level1Open(C);
    4: Note('info', C.Bare + ' offers no remote UI');
  end;
end;

procedure TMainForm.RequestUI(const Full, Node: string);
var
  N: string;
begin
  N := '';
  if Node <> '' then N := ' node="' + XmlEscape(Node) + '"';
  Note('info', 'opening ' + Node + ' on ' + Full);
  FLink.SendIQ(Full, 'get', '<get-ui xmlns="' + RUI_NS + '"' + N + '/>', @GetUIReply);
end;

procedure TMainForm.GetUIReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  D: TXMLDocument;
  E: TDOMElement;
  Doc: TRuiDoc;
  App: string;
begin
  if IqType <> 'result' then
  begin
    Note('error', 'get-ui: ' + ErrorText(Payload, App) + ' ' + App);
    Exit;
  end;
  if (Payload = nil) or (Payload.Name <> 'ui') then
  begin
    Note('error', 'get-ui: no <ui> in the reply');
    Exit;
  end;
  try
    E := ParseTag(Payload, D);
    try
      Doc := ParseUIElement(E, RuiFeatures, Length(Payload.XML));
    finally
      D.Free;
    end;
  except
    on X: ERuiReject do
    begin
      Note('error', 'UI rejected: ' + X.Message);   // never partly rendered
      Exit;
    end;
  end;
  ShowUI(Doc, From);
end;

procedure TMainForm.ShowUI(Doc: TRuiDoc; const From: string);
begin
  FRenderer.Clear;
  FreeAndNil(FSession);
  FImgWait.Clear;
  FSession := TRuiSession.Create(From, Doc);
  FSession.OnFocused := @KeyFocused;
  FHeader.Caption := '  ' + Doc.Title + '   (' + From + ', session ' + Doc.Session + ')';
  FRenderer.Build(FSession);
  FCloseUI.Enabled := True;
  Note('info', 'UI "' + Doc.Node + '" open, rev ' + IntToStr(Doc.Rev));
end;

function TMainForm.KeyFocused(const Key: string): Boolean;
begin
  Result := FRenderer.IsFocused(Key);
end;

procedure TMainForm.RendererEvent(Sender: TObject; const Source, AName, Value: string;
  Merge: Boolean);
begin
  if FSession = nil then Exit;
  if FLevel1 then
  begin
    if Source = 'l1-complete' then Level1Submit;   // Level 1 has no per-widget events
    Exit;
  end;
  if FSession.Queue(Source, AName, Value, Merge) then SendNextEvent;
end;

procedure TMainForm.SendNextEvent;
var
  X: string;
begin
  if (FSession = nil) or FPace.Enabled then Exit;
  // typing or dragging: later values replace the waiting one (SPEC 7.2)
  if GetTickCount64 - FLastEvent < EVENT_GAP_MS then
  begin
    FPace.Enabled := True;
    Exit;
  end;
  X := FSession.NextEventXML;
  if X <> '' then FLastEvent := GetTickCount64;
  if X <> '' then
    FLink.SendIQ(FSession.Provider, 'set', X, @EventReply, FSession, 30);
end;

procedure TMainForm.PaceTick(Sender: TObject);
begin
  FPace.Enabled := False;
  SendNextEvent;
end;

procedure TMainForm.EventReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  Cond, App: string;
begin
  if (FSession = nil) or (Ctx <> FSession) then Exit;
  FSession.EventDone;
  if IqType = 'result' then
  begin
    if (Payload <> nil) and (Payload.Name = 'patch') then ApplyPatchTag(Payload);
  end
  else if IqType = 'timeout' then
    Note('warn', 'no reply to the event within 30 s')
  else
  begin
    Cond := ErrorText(Payload, App);
    if (Pos('stale-ui', App) = 1) or (Pos('unknown-session', App) = 1) then
    begin
      Note('warn', App + ': fetching the UI again');
      RequestUI(FSession.Provider, FSession.Node);
      Exit;
    end;
    if Cond = 'resource-constraint' then Note('warn', 'provider is busy: slowing down')
    else Note('error', 'event refused: ' + Cond + ' ' + App);
  end;
  SendNextEvent;
end;

procedure TMainForm.ApplyPatchTag(Payload: TXMLTag);
var
  D: TXMLDocument;
  E: TDOMElement;
  P: TRuiPatch;
  ChangedKeys: TStringList;
  I: Integer;
begin
  try
    E := ParseTag(Payload, D);
    try
      P := ParsePatchElement(E, FSession.Doc);
    finally
      D.Free;
    end;
  except
    on X: ERuiReject do
    begin
      Note('error', 'patch rejected: ' + X.Message);
      Exit;
    end;
  end;
  ChangedKeys := TStringList.Create;
  try
    case FSession.ApplyPatch(P, ChangedKeys) of
      raApply:
        begin
          FRenderer.Refresh(ChangedKeys);
          for I := 0 to FSession.Notes.Count - 1 do
            Note(FSession.Notes.Names[I], FSession.Notes.ValueFromIndex[I]);
        end;
      raRefetch:
        begin
          Note('warn', 'revision gap: fetching the UI again');
          RequestUI(FSession.Provider, FSession.Node);
        end;
      raIgnore:
        LinkLog(Self, 'ignored patch rev ' + IntToStr(P.Rev) + ' (current '
          + IntToStr(FSession.Doc.Rev) + ')');
    end;
  finally
    ChangedKeys.Free;
    P.Free;
  end;
end;

procedure TMainForm.LinkPush(Sender: TObject; const From: string; Payload: TXMLTag);
var
  D: TXMLDocument;
  E: TDOMElement;
  Doc: TRuiDoc;
begin
  // SPEC 9.2: only from the session's provider, for the open session
  if (FSession = nil) or not SameJID(From, FSession.Provider)
     or (Payload.GetAttribute('session') <> FSession.Doc.Session) then
  begin
    LinkLog(Self, 'dropped push from ' + From);
    Exit;
  end;
  if Payload.Name = 'patch' then
    ApplyPatchTag(Payload)
  else if Payload.Name = 'closed' then
    EndSession('closed by provider: ' + Payload.GetAttribute('reason'))
  else if Payload.Name = 'ui' then
  begin
    try
      E := ParseTag(Payload, D);
      try
        Doc := ParseUIElement(E, RuiFeatures, Length(Payload.XML));
      finally
        D.Free;
      end;
    except
      on X: ERuiReject do
      begin
        Note('error', 'UI rejected: ' + X.Message);
        Exit;
      end;
    end;
    case FSession.CheckRev(Doc.Rev) of
      raApply: ShowUI(Doc, From);
      raRefetch:
        begin
          Doc.Free;
          RequestUI(FSession.Provider, FSession.Node);
        end;
    else
      Doc.Free;
    end;
  end;
end;

procedure TMainForm.RendererImage(Sender: TObject; const Key, Src: string);
var
  I: Integer;
begin
  if Pos('cid:', Src) <> 1 then Exit;          // https: needs #remote-media + consent
  I := FImages.IndexOf(Src);
  if I >= 0 then
  begin
    FRenderer.SetImage(Key, TPicture(FImages.Objects[I]));
    Exit;
  end;
  LoadImage(Key, Copy(Src, 5, MaxInt));
end;

procedure TMainForm.LoadImage(const Key, Cid: string);
begin
  if FSession = nil then Exit;
  FImgWait.Values[Key] := Cid;
  FLink.SendIQ(FSession.Provider, 'get', '<data xmlns="' + BOB_NS + '" cid="'
    + XmlEscape(Cid) + '"/>', @BobReply, nil, 15);
end;

procedure TMainForm.BobReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  Cid, Raw, Why: string;
  Bytes: RawByteString;
  W, H, I: Integer;
  St: TStringStream;
  Pic: TPicture;
begin
  if (IqType <> 'result') or (Payload = nil) or (Payload.Name <> 'data') then Exit;
  Cid := Payload.GetAttribute('cid');
  Raw := Payload.Data;
  if Length(Raw) > (MAX_IMAGE_BYTES * 4) div 3 + 8 then
  begin
    Note('error', 'image rejected: larger than 256 KiB');
    Exit;
  end;
  Bytes := DecodeStringBase64(StringReplace(StringReplace(Raw, #10, '', [rfReplaceAll]),
    #13, '', [rfReplaceAll]));
  if CheckImage(Bytes, W, H, Why) = ikNone then
  begin
    Note('error', 'image rejected: ' + Why);  // checked before decoding
    Exit;
  end;
  St := TStringStream.Create(Bytes);
  Pic := TPicture.Create;
  try
    Pic.LoadFromStream(St);
  except
    on E: Exception do
    begin
      Pic.Free;
      St.Free;
      Note('error', 'image rejected: ' + E.Message);
      Exit;
    end;
  end;
  St.Free;
  FImages.AddObject('cid:' + Cid, Pic);
  for I := 0 to FImgWait.Count - 1 do
    if FImgWait.ValueFromIndex[I] = Cid then
      FRenderer.SetImage(FImgWait.Names[I], Pic);
end;

{ ---- Level 1: XEP-0050 ad-hoc commands --------------------------------- }

procedure TMainForm.Level1Open(C: TContact);
begin
  Note('info', 'Level 1: listing commands of ' + C.Full);
  FLink.SendIQ(C.Full, 'get', '<query xmlns="' + DISCO_ITEMS + '" node="' + COMMANDS_NS + '"/>',
    @CmdListReply, C);
end;

procedure TMainForm.CmdListReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  I: Integer;
  Node: string;
begin
  Node := '';
  if (IqType = 'result') and (Payload <> nil) then
    for I := 0 to Payload.ChildTags.Count - 1 do
      if (Node = '') or (Payload.ChildTags[I].GetAttribute('node') = FOpenNode) then
        Node := Payload.ChildTags[I].GetAttribute('node');
  if Node = '' then
  begin
    Note('warn', From + ' lists no commands');
    Exit;
  end;
  EndSession('');
  FCmdJid := From;
  FCmdNode := Node;
  FCmdSid := '';
  Note('info', 'Level 1: executing ' + Node);
  FLink.SendIQ(From, 'set', '<command xmlns="' + COMMANDS_NS + '" node="' + XmlEscape(Node)
    + '" action="execute"/>', @CmdReply);
end;

procedure TMainForm.CmdReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  X, T: TXMLTag;
  I: Integer;
  Body, Title, Wtag, Cond, App: string;
  Doc: TRuiDoc;
begin
  if IqType <> 'result' then
  begin
    Cond := ErrorText(Payload, App);
    Note('error', 'command refused: ' + Cond + ' ' + App);
    Exit;
  end;
  if (Payload = nil) or (Payload.Name <> 'command') then Exit;
  FCmdSid := Payload.GetAttribute('sessionid');
  for I := 0 to Payload.ChildTags.Count - 1 do
    if Payload.ChildTags[I].Name = 'note' then
      Note(Payload.ChildTags[I].GetAttribute('type'), Payload.ChildTags[I].Data);
  X := Payload.GetFirstTag('x');
  if (Payload.GetAttribute('status') = 'completed') or (X = nil)
     or (X.GetAttribute('type') <> 'form') then
  begin
    if FLevel1 then EndSession('command completed');
    Exit;
  end;
  // the form becomes a <ui>: same parser, same limits, default widgets
  Title := X.GetBasicText('title');
  if Title = '' then Title := FCmdNode;
  Body := '';
  for I := 0 to X.ChildTags.Count - 1 do
  begin
    T := X.ChildTags[I];
    if (T.Name <> 'field') or (T.GetAttribute('var') = '') then Continue;
    if (T.GetAttribute('type') = 'hidden') or (T.GetAttribute('type') = 'fixed') then Continue;
    Wtag := DefaultWidget(T.GetAttribute('type'));
    if T.GetAttribute('type') = '' then Wtag := 'edit';
    if Wtag <> '' then
      Body := Body + '<' + Wtag + ' var="' + XmlEscape(T.GetAttribute('var')) + '"/>';
  end;
  Body := '<ui xmlns="' + RUI_NS + '" node="' + XmlEscape(FCmdNode) + '" session="l1-'
    + XmlEscape(FCmdSid) + '" rev="1" struct="1">' + X.XML
    + '<layout><window title="' + XmlEscape(Title) + '"><vbox>' + Body
    + '<button id="l1-complete" text="Complete" event="complete" style="primary"/>'
    + '</vbox></window></layout></ui>';
  try
    Doc := ParseUI(Body, RuiFeatures);
  except
    on E: ERuiReject do
    begin
      Note('error', 'form rejected: ' + E.Message);
      Exit;
    end;
  end;
  ShowUI(Doc, From);
  FLevel1 := True;
  FHeader.Caption := '  ' + Title + '   (Level 1 command "' + FCmdNode + '" on ' + From + ')';
end;

procedure TMainForm.Level1Submit;
var
  I, J: Integer;
  F: TRuiField;
  X: string;
begin
  X := '<x xmlns="' + XDATA_NS + '" type="submit">';
  for I := 0 to FSession.Doc.FieldCount - 1 do
  begin
    F := FSession.Doc.Field(I);
    if F.FieldType = 'fixed' then Continue;
    X := X + '<field var="' + XmlEscape(F.VarName) + '">';
    for J := 0 to F.Values.Count - 1 do
      X := X + '<value>' + XmlEscape(F.Values[J]) + '</value>';
    X := X + '</field>';
  end;
  X := X + '</x>';
  Note('info', 'Level 1: submitting ' + FCmdNode);
  FLink.SendIQ(FCmdJid, 'set', '<command xmlns="' + COMMANDS_NS + '" node="' + XmlEscape(FCmdNode)
    + '" sessionid="' + XmlEscape(FCmdSid) + '" action="complete">' + X + '</command>', @CmdReply);
end;

{ ---- the designer: this client as a provider ---------------------------- }

function TMainForm.FindDesigner(const Bare: string): TDesignForm;
var
  I: Integer;
begin
  for I := 0 to ComponentCount - 1 do
    if (Components[I] is TDesignForm) and (TDesignForm(Components[I]).Bare = LowerCase(Bare)) then
      Exit(TDesignForm(Components[I]));
  Result := nil;
end;

function TMainForm.OpenDesigner(const Bare: string): TDesignForm;
begin
  Result := FindDesigner(Bare);
  if Result = nil then
  begin
    Result := TDesignForm.CreateFor(Self, FProvider, Bare);
    Result.OnLiveView := @LiveClick;
    Note('info', 'designing a UI for ' + Bare + ': every change is sent live');
  end;
  Result.Show;
  Result.BringToFront;
end;

procedure TMainForm.DesignClick(Sender: TObject);
var
  C: TContact;
begin
  if FList.ItemIndex < 0 then
  begin
    Note('info', 'pick the contact to design a UI for first');
    Exit;
  end;
  C := TContact(FList.Items.Objects[FList.ItemIndex]);
  if C.Sub <> 'both' then
    Note('warn', C.Bare + ' sees the UI only once you are subscribed to each other (both)');
  OpenDesigner(C.Bare);
end;

function TMainForm.ContactAllowed(const Bare: string): Boolean;
var
  C: TContact;
begin
  // SPEC 10.1: mutual subscription; the design itself names the contact
  C := Contact(Bare, False);
  Result := (C <> nil) and (C.Sub = 'both');
end;

procedure TMainForm.ProviderLog(Sender: TObject; const AText: string);
var
  I: Integer;
begin
  LinkLog(Self, 'provider: ' + AText);
  for I := 0 to ComponentCount - 1 do
    if (Components[I] is TDesignForm)
       and (Pos(TDesignForm(Components[I]).Bare, LowerCase(AText)) > 0) then
      TDesignForm(Components[I]).Activity(AText)
    else if (Components[I] is TLiveForm)
       and (Pos(TLiveForm(Components[I]).Bare, LowerCase(AText)) > 0) then
      TLiveForm(Components[I]).Activity(AText);
end;

procedure TMainForm.ProviderChange(Sender: TObject);
var
  I: Integer;
begin
  for I := 0 to ComponentCount - 1 do
    if Components[I] is TDesignForm then TDesignForm(Components[I]).UpdateViewers
    else if Components[I] is TLiveForm then TLiveForm(Components[I]).UpdateView;
end;

{ ---- the live view of a UI designed here --------------------------------- }

function TMainForm.FindLive(const Bare: string): TLiveForm;
var
  I: Integer;
begin
  for I := 0 to ComponentCount - 1 do
    if (Components[I] is TLiveForm) and (TLiveForm(Components[I]).Bare = LowerCase(Bare)) then
      Exit(TLiveForm(Components[I]));
  Result := nil;
end;

procedure TMainForm.OpenLive(const Bare: string);
var
  F: TLiveForm;
begin
  F := FindLive(Bare);
  if F = nil then F := TLiveForm.CreateFor(Self, FProvider, Bare);
  F.Show;
  F.BringToFront;
end;

procedure TMainForm.LiveClick(Sender: TObject);
var
  C: TContact;
begin
  if Sender is TDesignForm then
  begin
    OpenLive(TDesignForm(Sender).Bare);
    Exit;
  end;
  C := Selected;
  if C = nil then Exit;
  if FProvider.DesignFor(C.Bare, False) = nil then
    Note('info', 'you have not designed a UI for ' + C.Bare + ' yet')
  else
    OpenLive(C.Bare);
end;

procedure TMainForm.ProviderLive(Sender: TObject; const AText: string);
var
  F: TLiveForm;
begin
  F := FindLive(AText);
  if F = nil then Exit;
  F.UpdateView;
  if FLiveJid <> '' then LinkLog(Self, 'live view:' + F.StateText);   // scripted runs
end;

{ ---- contacts: add, edit, remove, requests ------------------------------- }

function TMainForm.Selected: TContact;
begin
  Result := nil;
  if FList.ItemIndex < 0 then Note('info', 'pick a contact first')
  else Result := TContact(FList.Items.Objects[FList.ItemIndex]);
end;

procedure TMainForm.RosterReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
var
  App: string;
begin
  // on success the server's roster push has already updated the list
  if IqType <> 'result' then
    Note('error', 'the server did not change the contact: ' + ErrorText(Payload, App));
end;

procedure TMainForm.AddContact(const Bare, AName: string; Groups: TStrings);
begin
  FLink.SetContact(Bare, AName, Groups, @RosterReply);
  FLink.SendSubscription(Bare, 'subscribe');
  Note('info', 'asked ' + Bare + ' to be a contact');
end;

procedure TMainForm.AddClick(Sender: TObject);
var
  J, N: string;
  Groups, Taken: TStringList;
begin
  J := '';
  N := '';
  Groups := TStringList.Create;
  Taken := TStringList.Create;
  try
    Taken.Assign(FContacts);
    Taken.Add(LowerCase(BareJID(FLink.OwnJID)));
    if not EditContact(Self, True, J, N, Groups, Taken) or not FLink.LoggedIn then Exit;
    if FRequests.IndexOf(J) >= 0 then AnswerRequest(J, True);   // they asked first
    AddContact(J, N, Groups);
  finally
    Groups.Free;
    Taken.Free;
  end;
end;

procedure TMainForm.EditClick(Sender: TObject);
var
  C: TContact;
  J, N: string;
  Groups: TStringList;
begin
  C := Selected;
  if C = nil then Exit;
  J := C.Bare;                       // C may be gone when the dialog closes
  N := C.Name;
  Groups := TStringList.Create;
  try
    Groups.Assign(C.Groups);
    if not EditContact(Self, False, J, N, Groups, nil) or not FLink.LoggedIn then Exit;
    if Contact(J, False) = nil then
      Note('warn', J + ' was removed meanwhile')
    else
      FLink.SetContact(J, N, Groups, @RosterReply);
  finally
    Groups.Free;
  end;
end;

procedure TMainForm.RemoveClick(Sender: TObject);
var
  C: TContact;
  J: string;
begin
  C := Selected;
  if C = nil then Exit;
  J := C.Bare;
  if MessageDlg('Remove contact', 'Remove ' + J + ' from your contacts?' + LineEnding
       + 'You will no longer see each other online, and UIs between you close.'
       , mtConfirmation, [mbYes, mbNo], 0) <> mrYes then Exit;
  if FLink.LoggedIn then FLink.RemoveContact(J, @RosterReply);
end;

procedure TMainForm.SubscriptionIn(const Bare, Typ: string);
var
  C: TContact;
begin
  C := Contact(Bare, False);
  if Typ = 'subscribed' then Note('info', Bare + ' accepted your request')
  else if Typ = 'unsubscribed' then Note('info', Bare + ' declined or ended the subscription')
  else if Typ = 'subscribe' then
  begin
    if C <> nil then
    begin
      // the user added this contact, so the answer is known; make it mutual
      FLink.SendSubscription(Bare, 'subscribed');
      if ((C.Sub = 'none') or (C.Sub = 'from')) and not C.Asked then
        FLink.SendSubscription(Bare, 'subscribe');
    end
    else if (FRequests.IndexOf(Bare) < 0) and (FRequests.Count < MAX_REQUESTS) then
    begin
      FRequests.Add(Bare);
      Note('info', Bare + ' wants to add you');
      ShowRequests;
    end;
  end;
end;

procedure TMainForm.ShowRequests;
begin
  FReqBar.Visible := FRequests.Count > 0;
  if FRequests.Count = 0 then Exit;
  FReqLbl.Caption := FRequests[0] + ' wants to add you as a contact';
  if FRequests.Count > 1 then
    FReqLbl.Caption := FReqLbl.Caption + ' (' + IntToStr(FRequests.Count - 1) + ' more)';
end;

procedure TMainForm.AnswerRequest(const Bare: string; Accept: Boolean);
var
  I: Integer;
begin
  I := FRequests.IndexOf(Bare);
  if I < 0 then Exit;
  FRequests.Delete(I);
  if Accept then FLink.SendSubscription(Bare, 'subscribed')
  else FLink.SendSubscription(Bare, 'unsubscribed');
  ShowRequests;
end;

procedure TMainForm.AcceptClick(Sender: TObject);
var
  J: string;
  Groups: TStringList;
begin
  if FRequests.Count = 0 then Exit;
  J := FRequests[0];
  AnswerRequest(J, True);
  if Contact(J, False) <> nil then Exit;
  Groups := TStringList.Create;
  try
    AddContact(J, '', Groups);       // mutual, as UIs need it
  finally
    Groups.Free;
  end;
end;

procedure TMainForm.DeclineClick(Sender: TObject);
begin
  if FRequests.Count > 0 then AnswerRequest(FRequests[0], False);
end;

{ --contact=add:JID[:NAME] | rename:JID:NAME | remove:JID | accept:JID | decline:JID }
procedure TMainForm.ScriptedContact;
var
  L, Groups: TStringList;
  Op, J, N: string;
begin
  L := TStringList.Create;
  Groups := TStringList.Create;
  try
    L.StrictDelimiter := True;
    L.Delimiter := ':';
    L.DelimitedText := FContactOp;
    if L.Count < 2 then
    begin
      FContactOp := '';
      Exit;
    end;
    Op := L[0];
    J := LowerCase(L[1]);
    N := '';
    if L.Count > 2 then N := L[2];
    if (Op = 'accept') or (Op = 'decline') then
    begin
      if (FRequests.Count = 0) or (FRequests[0] <> J) then Exit;   // not here yet
      if Op = 'accept' then AcceptClick(Self) else DeclineClick(Self);
    end
    else if not ValidContactJID(J) then Note('error', 'not a contact address: ' + J)
    else if Op = 'add' then AddContact(J, N, Groups)
    else if Contact(J, False) = nil then Note('error', J + ' is not a contact')
    else if Op = 'rename' then FLink.SetContact(J, N, Contact(J, False).Groups, @RosterReply)
    else if Op = 'remove' then FLink.RemoveContact(J, @RosterReply);
    FContactOp := '';
  finally
    L.Free;
    Groups.Free;
  end;
end;

procedure TMainForm.ProviderReload(Sender: TObject; const AText: string);
begin
  if FindDesigner(AText) <> nil then FindDesigner(AText).Reloaded;
end;

procedure TMainForm.CloseUIClick(Sender: TObject);
begin
  EndSession('');
end;

procedure TMainForm.CloseReply(Sender: TObject; const IqType, From: string;
  Payload: TXMLTag; Ctx: TObject);
begin
end;

procedure TMainForm.EndSession(const Why: string);
begin
  if FSession = nil then Exit;
  if (Why = '') and FLink.LoggedIn then
  begin
    if FLevel1 then
      FLink.SendIQ(FCmdJid, 'set', '<command xmlns="' + COMMANDS_NS + '" node="'
        + XmlEscape(FCmdNode) + '" sessionid="' + XmlEscape(FCmdSid)
        + '" action="cancel"/>', @CloseReply)
    else
      FLink.SendIQ(FSession.Provider, 'set', FSession.CloseXML, @CloseReply);
  end;
  FLevel1 := False;
  FRenderer.Clear;
  FreeAndNil(FSession);
  FCloseUI.Enabled := False;
  FHeader.Caption := '  Pick a contact with a UI badge';
  if Why <> '' then Note('info', Why);
end;

end.
