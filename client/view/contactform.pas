{ The add / edit contact dialog. The JID is fixed once a contact exists
  (another JID is another contact); the name and the groups can change. }
unit contactform;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, xmpplink;

{ True when the user pressed OK with valid input. Groups: edited in place.
  Taken: JIDs that cannot be added (already contacts, or the own account). }
function EditContact(AOwner: TComponent; IsNew: Boolean; var JID, AName: string;
  Groups, Taken: TStrings): Boolean;

implementation

type
  TContactForm = class(TForm)
  private
    FJid, FName, FGroups: TEdit;
    FError: TLabel;
    FIsNew: Boolean;
    FTaken: TStrings;
    function AddRow(AParent: TWinControl; const ACaption: string): TEdit;
    procedure OkClick(Sender: TObject);
  public
    constructor CreateFor(AOwner: TComponent; IsNew: Boolean; Taken: TStrings);
  end;

function TContactForm.AddRow(AParent: TWinControl; const ACaption: string): TEdit;
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Parent := AParent;
  L.Caption := ACaption;
  L.Layout := tlCenter;
  Result := TEdit.Create(Self);
  Result.Parent := AParent;
  Result.Constraints.MinWidth := 260;
end;

constructor TContactForm.CreateFor(AOwner: TComponent; IsNew: Boolean; Taken: TStrings);
var
  Box, Btns: TPanel;
  B: TButton;
begin
  inherited CreateNew(AOwner);
  FIsNew := IsNew;
  FTaken := Taken;
  if IsNew then Caption := 'Add contact' else Caption := 'Edit contact';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  Width := 400;
  Height := 210;

  Btns := TPanel.Create(Self);
  Btns.Parent := Self;
  Btns.Align := alBottom;
  Btns.Height := 44;
  Btns.BevelOuter := bvNone;
  Btns.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Btns.ChildSizing.ControlsPerLine := 2;
  Btns.ChildSizing.LeftRightSpacing := 12;
  Btns.ChildSizing.TopBottomSpacing := 6;
  Btns.ChildSizing.HorizontalSpacing := 8;
  B := TButton.Create(Self);
  B.Parent := Btns;
  B.Default := True;
  if IsNew then B.Caption := 'Add' else B.Caption := 'Save';
  B.OnClick := @OkClick;
  B := TButton.Create(Self);
  B.Parent := Btns;
  B.Caption := 'Cancel';
  B.Cancel := True;
  B.ModalResult := mrCancel;

  Box := TPanel.Create(Self);
  Box.Parent := Self;
  Box.Align := alTop;
  Box.AutoSize := True;
  Box.BevelOuter := bvNone;
  Box.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Box.ChildSizing.ControlsPerLine := 2;
  Box.ChildSizing.LeftRightSpacing := 12;
  Box.ChildSizing.TopBottomSpacing := 10;
  Box.ChildSizing.HorizontalSpacing := 8;
  Box.ChildSizing.VerticalSpacing := 6;
  FJid := AddRow(Box, 'Address (JID)');
  FJid.TextHint := 'name@server';
  FJid.Enabled := IsNew;
  FName := AddRow(Box, 'Name');
  FGroups := AddRow(Box, 'Groups');
  FGroups.TextHint := 'comma-separated, optional';

  FError := TLabel.Create(Self);
  FError.Parent := Self;
  FError.Align := alClient;
  FError.BorderSpacing.Around := 12;
  FError.ShowAccelChar := False;
  FError.WordWrap := True;
  FError.Font.Color := $000000C0;
end;

procedure TContactForm.OkClick(Sender: TObject);
var
  J: string;
begin
  J := LowerCase(Trim(FJid.Text));
  if FIsNew and not ValidContactJID(J) then
    FError.Caption := 'Type an address like name@server'
  else if FIsNew and (FTaken.IndexOf(J) >= 0) then
    FError.Caption := J + ' is already in your contacts (or is you)'
  else
    ModalResult := mrOk;
end;

function EditContact(AOwner: TComponent; IsNew: Boolean; var JID, AName: string;
  Groups, Taken: TStrings): Boolean;
var
  F: TContactForm;
  I: Integer;
  Old: string;
  L: TStringList;
begin
  F := TContactForm.CreateFor(AOwner, IsNew, Taken);
  L := TStringList.Create;
  try
    Old := '';
    for I := 0 to Groups.Count - 1 do
    begin
      if I > 0 then Old := Old + ', ';
      Old := Old + Groups[I];
    end;
    F.FJid.Text := JID;
    F.FName.Text := AName;
    F.FGroups.Text := Old;
    if IsNew then F.ActiveControl := F.FJid else F.ActiveControl := F.FName;
    Result := F.ShowModal = mrOk;
    if not Result then Exit;
    JID := LowerCase(Trim(F.FJid.Text));
    AName := Trim(F.FName.Text);
    if F.FGroups.Text = Old then Exit;       // keeps a group whose name has a comma
    L.StrictDelimiter := True;
    L.Delimiter := ',';
    L.DelimitedText := F.FGroups.Text;
    Groups.Clear;
    for I := 0 to L.Count - 1 do
      if (Trim(L[I]) <> '') and (Groups.IndexOf(Trim(L[I])) < 0) then
        Groups.Add(Trim(L[I]));
  finally
    L.Free;
    F.Free;
  end;
end;

end.
