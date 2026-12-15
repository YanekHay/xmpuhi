{ The live view: the UI a contact has open right now, with everything they
  typed, ticked and dragged, in real controls. It follows every event of the
  contact and every edit in the designer. It works both ways: a change made
  here shows up on the contact's screen (TRuiProvider.SetValue). }
unit liveform;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics,
  ruimodel, ruiparser, ruisession, ruidesign, ruirenderer, ruiprovider;

type
  TLiveForm = class(TForm)
  private
    FProvider: TRuiProvider;
    FBare: string;
    FWhich: TComboBox;           // one entry per open window of the contact
    FStatus, FAction: TLabel;
    FHost: TScrollBox;
    FRenderer: TRuiRenderer;
    FSession: TRuiSession;       // our copy of what the contact sees
    FUpdating: Boolean;
    procedure WhichChange(Sender: TObject);
    procedure ControlUsed(Sender: TObject; const Source, AName, Value: string; Merge: Boolean);
    procedure FormClosing(Sender: TObject; var CloseAction: TCloseAction);
    procedure DropCopy;
    function Current: TServeSession;
  public
    constructor CreateFor(AOwner: TComponent; AProvider: TRuiProvider; const ABare: string);
    destructor Destroy; override;
    procedure UpdateView;
    procedure Activity(const S: string);
    { As if the user had changed the control here (scripted runs). }
    procedure SetField(const AVar, AValue: string);
    { var=value of every field shown, for tests. '' when nothing is open. }
    function StateText: string;
    property Bare: string read FBare;
  end;

implementation

constructor TLiveForm.CreateFor(AOwner: TComponent; AProvider: TRuiProvider; const ABare: string);
begin
  inherited CreateNew(AOwner);
  FProvider := AProvider;
  FBare := LowerCase(ABare);
  Caption := 'Live view: ' + FBare;
  Width := 620;
  Height := 520;
  Position := poMainFormCenter;
  OnClose := @FormClosing;

  FStatus := TLabel.Create(Self);
  FStatus.Parent := Self;
  FStatus.Align := alTop;
  FStatus.BorderSpacing.Around := 6;
  FStatus.ShowAccelChar := False;
  FStatus.WordWrap := True;
  FStatus.Font.Style := [fsBold];
  FWhich := TComboBox.Create(Self);
  FWhich.Parent := Self;
  FWhich.Align := alTop;
  FWhich.Top := 40;
  FWhich.Style := csDropDownList;
  FWhich.Visible := False;
  FWhich.OnChange := @WhichChange;
  FAction := TLabel.Create(Self);
  FAction.Parent := Self;
  FAction.Align := alBottom;
  FAction.BorderSpacing.Around := 6;
  FAction.ShowAccelChar := False;
  FHost := TScrollBox.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FRenderer := TRuiRenderer.Create(FHost);
  FRenderer.OnEvent := @ControlUsed;
  UpdateView;
end;

destructor TLiveForm.Destroy;
begin
  DropCopy;
  FRenderer.Free;
  inherited;
end;

procedure TLiveForm.FormClosing(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caFree;         // the contact's UI stays open
end;

procedure TLiveForm.DropCopy;
begin
  FRenderer.Clear;
  FreeAndNil(FSession);
end;

function TLiveForm.Current: TServeSession;
begin
  if FWhich.ItemIndex < 0 then Result := nil
  else Result := FProvider.SessionOf(FWhich.Items[FWhich.ItemIndex]);
end;

procedure TLiveForm.WhichChange(Sender: TObject);
begin
  if not FUpdating then UpdateView;
end;

procedure TLiveForm.UpdateView;
var
  L, Keys: TStringList;
  Sel: string;
  S: TServeSession;
  Doc: TRuiDoc;
begin
  L := TStringList.Create;
  FUpdating := True;
  try
    FProvider.ListSessions(FBare, L);
    Sel := '';
    if FWhich.ItemIndex >= 0 then Sel := FWhich.Items[FWhich.ItemIndex];
    if L.Text <> FWhich.Items.Text then
    begin
      FWhich.Items.Assign(L);
      FWhich.ItemIndex := L.IndexOf(Sel);
      if FWhich.ItemIndex < 0 then FWhich.ItemIndex := L.Count - 1;   // the newest
      FWhich.Visible := L.Count > 1;
    end;
  finally
    FUpdating := False;
    L.Free;
  end;
  S := Current;
  if S = nil then
  begin
    DropCopy;
    FStatus.Caption := FBare + ' does not have the UI open right now. It appears here when they open it.';
    Exit;
  end;
  FStatus.Caption := 'Live with ' + S.Full + '. What you change here changes on their screen.';
  try
    Doc := ParseUI(FProvider.SessionXML(S), [rfCanvas]);
  except
    on E: ERuiReject do
    begin
      DropCopy;
      FStatus.Caption := 'Cannot show this UI: ' + E.Message;
      Exit;
    end;
  end;
  if FSession <> nil then
  begin
    Keys := TStringList.Create;
    try
      if SyncDoc(FSession.Doc, Doc, Keys) then
      begin
        Doc.Free;
        FRenderer.Refresh(Keys);     // in place: keeps focus and caret
        Exit;
      end;
    finally
      Keys.Free;
    end;
  end;
  DropCopy;
  FSession := TRuiSession.Create(S.Full, Doc);
  FRenderer.Build(FSession);
end;

procedure TLiveForm.ControlUsed(Sender: TObject; const Source, AName, Value: string; Merge: Boolean);
var
  S: TServeSession;
  F: TRuiField;
  V: string;
  I: Integer;
begin
  S := Current;
  if (S = nil) or (FSession = nil) or (S.Id <> FSession.Doc.Session) then Exit;
  F := FSession.Doc.FieldByVar(Source);
  if F = nil then
  begin
    FProvider.Press(S, Source);         // a button: the contact gets a note
    Exit;
  end;
  V := '';
  for I := 0 to F.Values.Count - 1 do
  begin
    if I > 0 then V := V + #10;
    V := V + F.Values[I];
  end;
  if not FProvider.SetValue(S, Source, V) then
    Activity('not a valid value for ' + Source);
end;

procedure TLiveForm.SetField(const AVar, AValue: string);
var
  S: TServeSession;
begin
  S := Current;
  if S <> nil then FProvider.SetValue(S, AVar, AValue);
end;

procedure TLiveForm.Activity(const S: string);
begin
  FAction.Caption := FormatDateTime('hh:nn:ss ', Now)
    + StringReplace(Copy(S, 1, 200), #10, ' ', [rfReplaceAll]);
end;

function TLiveForm.StateText: string;
var
  I: Integer;
begin
  Result := '';
  if FSession = nil then Exit;
  for I := 0 to FSession.Doc.FieldCount - 1 do
    Result := Result + ' ' + FSession.Doc.Field(I).VarName + '="'
      + StringReplace(Trim(FSession.Doc.Field(I).Values.Text), #10, '|', [rfReplaceAll]) + '"';
end;

end.
