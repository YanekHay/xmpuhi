{ Builds LCL controls for a validated TRuiDoc (SPEC 6, Appendix A) and keeps
  them in sync with the session model. All provider text is plain text:
  ShowAccelChar is off, and '&' is doubled where a caption has no such switch
  (SPEC 9.2). One handler per event kind; controls map back to widget keys
  through a string list, not through Tag casts. }
unit ruirenderer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, StdCtrls, ExtCtrls, ComCtrls, Forms, Graphics,
  Spin, CheckLst, Dialogs, LCLIntf, Math, contnrs, ruimodel, ruiparser, ruisession;

type
  TRuiEventProc = procedure(Sender: TObject; const Source, Name, Value: string;
    Merge: Boolean) of object;
  TRuiImageProc = procedure(Sender: TObject; const Key, Src: string) of object;

  TRuiRenderer = class
  private
    FHost: TWinControl;
    FWindow: TPanel;
    FTitle: TLabel;
    FSession: TRuiSession;
    FKeys: TStringList;          // key -> input/display control (Objects)
    FBoxes: TStringList;         // key -> outer control (wrapper with caption)
    FAutoBoxes: TFPList;         // hbox panels with orient="auto"
    FExtra: TFPObjectList;       // synthetic nodes for unplaced fields
    FUpdating: Boolean;
    FOnEvent: TRuiEventProc;
    FOnImage: TRuiImageProc;
    function Make(N: TRuiNode; AParent: TWinControl): TControl;
    function MakeBox(N: TRuiNode; AParent: TWinControl; PerLine: Integer): TPanel;
    function MakeInput(N: TRuiNode; AParent: TWinControl; out Outer: TControl): TControl;
    function KeyOf(Sender: TObject): string;
    procedure Register(const Key: string; Inner, Outer: TControl);
    procedure ApplyCommon(N: TRuiNode; C, Outer: TControl);
    procedure ApplyGeometry(N: TRuiNode; Outer: TControl);
    procedure WriteControl(const Key: string);
    procedure WriteNode(N: TRuiNode; C, Outer: TControl);
    procedure ReadControl(const Key: string);
    procedure Fire(const Key: string; IsRelease: Boolean);
    procedure CtlChange(Sender: TObject);
    procedure CtlClick(Sender: TObject);
    procedure CtlRelease(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure CtlKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure CtlKeyPress(Sender: TObject; var Key: Char);
    procedure ImageClick(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure LinkClick(Sender: TObject);
    procedure HostResize(Sender: TObject);
  public
    constructor Create(AHost: TWinControl);
    destructor Destroy; override;
    procedure Build(ASession: TRuiSession);
    procedure Clear;
    procedure Refresh(Keys: TStrings);
    procedure SetImage(const Key: string; Pic: TPicture);
    function IsFocused(const Key: string): Boolean;
    procedure Relayout;
    property OnEvent: TRuiEventProc read FOnEvent write FOnEvent;
    property OnImage: TRuiImageProc read FOnImage write FOnImage;
  end;

function PlainCaption(const S: string): string;

implementation

function PlainCaption(const S: string): string;
begin
  Result := StringReplace(S, '&', '&&', [rfReplaceAll]);
end;

function DefaultTrigger(const Tag: string): string;
begin
  case Tag of
    'edit', 'password', 'textarea': Result := 'none';
    'slider': Result := 'release';
  else
    Result := 'change';
  end;
end;

{ TRuiRenderer }

constructor TRuiRenderer.Create(AHost: TWinControl);
begin
  FHost := AHost;
  FKeys := TStringList.Create;
  FBoxes := TStringList.Create;
  FAutoBoxes := TFPList.Create;
  FExtra := TFPObjectList.Create(True);
  FHost.OnResize := @HostResize;
end;

destructor TRuiRenderer.Destroy;
begin
  Clear;
  FKeys.Free;
  FBoxes.Free;
  FAutoBoxes.Free;
  FExtra.Free;
  inherited;
end;

procedure TRuiRenderer.Clear;
begin
  FKeys.Clear;
  FBoxes.Clear;
  FAutoBoxes.Clear;
  FTitle := nil;
  FreeAndNil(FWindow);
  FExtra.Clear;
  FSession := nil;
end;

procedure TRuiRenderer.Register(const Key: string; Inner, Outer: TControl);
begin
  if Key = '' then Exit;
  FKeys.AddObject(Key, Inner);
  FBoxes.AddObject(Key, Outer);
end;

function TRuiRenderer.KeyOf(Sender: TObject): string;
var
  I: Integer;
begin
  I := FKeys.IndexOfObject(Sender);
  if I < 0 then Result := '' else Result := FKeys[I];
end;

function TRuiRenderer.MakeBox(N: TRuiNode; AParent: TWinControl; PerLine: Integer): TPanel;
var
  Sp: Integer;
begin
  Result := TPanel.Create(FWindow);
  Result.Parent := AParent;
  Result.BevelOuter := bvNone;
  Result.Caption := '';
  Result.AutoSize := True;
  Sp := StrToIntDef(N.Attr('spacing'), 6);
  Result.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Result.ChildSizing.ControlsPerLine := PerLine;
  Result.ChildSizing.HorizontalSpacing := Sp;
  Result.ChildSizing.VerticalSpacing := Sp;
  Result.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  Result.ChildSizing.ShrinkHorizontal := crsHomogenousChildResize;
end;

procedure TRuiRenderer.ApplyGeometry(N: TRuiNode; Outer: TControl);
var
  W, H: Integer;
begin
  // SPEC 6.2 #canvas: a fixed-size area, children at x/y with optional w/h
  if N.Tag = 'canvas' then
  begin
    W := StrToIntDef(N.Attr('width'), 100);
    H := StrToIntDef(N.Attr('height'), 100);
    // constraints, because the parent box would stretch it to its width
    Outer.Constraints.MinWidth := 0;
    Outer.Constraints.MaxWidth := 0;
    Outer.Constraints.MinHeight := 0;
    Outer.Constraints.MaxHeight := 0;
    Outer.SetBounds(Outer.Left, Outer.Top, W, H);
    Outer.Constraints.MinWidth := W;
    Outer.Constraints.MaxWidth := W;
    Outer.Constraints.MinHeight := H;
    Outer.Constraints.MaxHeight := H;
  end
  else if (N.Parent <> nil) and (N.Parent.Tag = 'canvas') then
  begin
    if N.HasAttr('w') or N.HasAttr('h') then Outer.AutoSize := False;
    Outer.SetBounds(StrToIntDef(N.Attr('x'), 0), StrToIntDef(N.Attr('y'), 0),
      StrToIntDef(N.Attr('w'), Outer.Width), StrToIntDef(N.Attr('h'), Outer.Height));
  end;
end;

procedure TRuiRenderer.ApplyCommon(N: TRuiNode; C, Outer: TControl);
begin
  Outer.Visible := N.Attr('visible', 'true') = 'true';
  C.Enabled := N.Attr('enabled', 'true') = 'true';
  C.Hint := N.Attr('hint');
  C.ShowHint := C.Hint <> '';
end;

function TRuiRenderer.MakeInput(N: TRuiNode; AParent: TWinControl; out Outer: TControl): TControl;
var
  F: TRuiField;
  Cap: string;
  Box: TPanel;
  L: TLabel;
  Host: TWinControl;
begin
  F := FSession.Doc.FieldByVar(N.Attr('var'));
  Cap := N.Attr('text', F.LabelText);
  Host := AParent;
  Box := nil;
  // caption above the control, except where the control shows it itself
  if (Cap <> '') and not ((N.Tag = 'checkbox') or (N.Tag = 'switch') or (N.Tag = 'radio')) then
  begin
    Box := TPanel.Create(FWindow);
    Box.Parent := AParent;
    Box.BevelOuter := bvNone;
    Box.Caption := '';
    Box.AutoSize := True;
    Box.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
    Box.ChildSizing.ControlsPerLine := 1;
    Box.ChildSizing.VerticalSpacing := 2;
    Box.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
    L := TLabel.Create(FWindow);
    L.Parent := Box;
    L.ShowAccelChar := False;
    L.Caption := Cap;
    Host := Box;
  end;
  case N.Tag of
    'edit', 'password', 'date', 'time', 'datetime', 'jid':
      begin
        Result := TEdit.Create(FWindow);
        TEdit(Result).MaxLength := StrToIntDef(N.Attr('maxlength'), 0);
        TEdit(Result).TextHint := N.Attr('placeholder');
        if N.Tag = 'password' then TEdit(Result).PasswordChar := '*';
        TEdit(Result).OnChange := @CtlChange;
        TEdit(Result).OnKeyPress := @CtlKeyPress;
      end;
    'textarea', 'jidlist':
      begin
        Result := TMemo.Create(FWindow);
        TMemo(Result).Height := 18 * StrToIntDef(N.Attr('rows'), 4) + 8;
        TMemo(Result).MaxLength := StrToIntDef(N.Attr('maxlength'), 0);
        TMemo(Result).ScrollBars := ssAutoVertical;
        TMemo(Result).OnChange := @CtlChange;
      end;
    'spin':
      if F.Datatype = 'xs:decimal' then
      begin
        Result := TFloatSpinEdit.Create(FWindow);
        TFloatSpinEdit(Result).MinValue := StrToFloatDef(F.RangeMin, -1e9);
        TFloatSpinEdit(Result).MaxValue := StrToFloatDef(F.RangeMax, 1e9);
        TFloatSpinEdit(Result).Increment := StrToFloatDef(N.Attr('step'), 1);
        TFloatSpinEdit(Result).OnChange := @CtlChange;
      end
      else
      begin
        Result := TSpinEdit.Create(FWindow);
        TSpinEdit(Result).MinValue := StrToIntDef(F.RangeMin, -1000000000);
        TSpinEdit(Result).MaxValue := StrToIntDef(F.RangeMax, 1000000000);
        TSpinEdit(Result).Increment := StrToIntDef(N.Attr('step'), 1);
        TSpinEdit(Result).OnChange := @CtlChange;
      end;
    'slider':
      begin
        Result := TTrackBar.Create(FWindow);
        TTrackBar(Result).Min := StrToIntDef(F.RangeMin, 0);
        TTrackBar(Result).Max := StrToIntDef(F.RangeMax, 100);
        TTrackBar(Result).Frequency := StrToIntDef(N.Attr('step'), 1);
        TTrackBar(Result).Height := 36;
        TTrackBar(Result).OnChange := @CtlChange;
        TTrackBar(Result).OnMouseUp := @CtlRelease;
        TTrackBar(Result).OnKeyUp := @CtlKeyUp;
      end;
    'checkbox':
      begin
        Result := TCheckBox.Create(FWindow);
        TCheckBox(Result).Caption := PlainCaption(Cap);
        TCheckBox(Result).OnChange := @CtlChange;
      end;
    'switch':
      begin
        Result := TToggleBox.Create(FWindow);
        TToggleBox(Result).Caption := PlainCaption(Cap);
        TToggleBox(Result).OnChange := @CtlChange;
      end;
    'dropdown', 'combo':
      begin
        Result := TComboBox.Create(FWindow);
        if N.Tag = 'dropdown' then TComboBox(Result).Style := csDropDownList
        else TComboBox(Result).Style := csDropDown;
        TComboBox(Result).MaxLength := StrToIntDef(N.Attr('maxlength'), 0);
        TComboBox(Result).OnChange := @CtlChange;
      end;
    'radio':
      begin
        Result := TRadioGroup.Create(FWindow);
        TRadioGroup(Result).Caption := PlainCaption(Cap);
        TRadioGroup(Result).Columns := StrToIntDef(N.Attr('columns'), 1);
        TRadioGroup(Result).AutoSize := True;
        TRadioGroup(Result).OnClick := @CtlChange;
      end;
    'listbox':
      begin
        Result := TListBox.Create(FWindow);
        TListBox(Result).MultiSelect := F.FieldType = 'list-multi';
        TListBox(Result).Height := 20 * StrToIntDef(N.Attr('rows'), 4) + 4;
        TListBox(Result).OnSelectionChange := nil;
        TListBox(Result).OnClick := @CtlChange;
      end;
    'checklist':
      begin
        Result := TCheckListBox.Create(FWindow);
        TCheckListBox(Result).Height := 20 * 4 + 4;
        TCheckListBox(Result).OnClickCheck := @CtlChange;
      end;
  else
    raise ERuiReject.Create('no control for ' + N.Tag);
  end;
  TWinControl(Result).Parent := Host;
  if Box <> nil then Outer := Box else Outer := Result;
end;

function TRuiRenderer.Make(N: TRuiNode; AParent: TWinControl): TControl;
var
  I: Integer;
  C, Outer: TControl;
  P: TWinControl;
  Pg: TPageControl;
  Ts: TTabSheet;
begin
  Outer := nil;
  case N.Tag of
    'vbox':
      begin
        Result := MakeBox(N, AParent, 1);
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), TWinControl(Result));
      end;
    'hbox':
      begin
        Result := MakeBox(N, AParent, Max(1, N.ChildCount));
        if N.Attr('orient') = 'auto' then FAutoBoxes.Add(Result);
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), TWinControl(Result));
      end;
    'grid':
      begin
        Result := MakeBox(N, AParent, StrToIntDef(N.Attr('columns'), 1));
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), TWinControl(Result));
      end;
    'group':
      begin
        Result := TGroupBox.Create(FWindow);
        TGroupBox(Result).Parent := AParent;
        TGroupBox(Result).Caption := PlainCaption(N.Attr('label'));
        TGroupBox(Result).AutoSize := True;
        TGroupBox(Result).ChildSizing.Layout := cclLeftToRightThenTopToBottom;
        TGroupBox(Result).ChildSizing.ControlsPerLine := 1;
        TGroupBox(Result).ChildSizing.LeftRightSpacing := 8;
        TGroupBox(Result).ChildSizing.TopBottomSpacing := 6;
        TGroupBox(Result).ChildSizing.VerticalSpacing := 6;
        TGroupBox(Result).ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), TWinControl(Result));
      end;
    'canvas':
      begin
        Result := TPanel.Create(FWindow);
        TPanel(Result).Parent := AParent;
        TPanel(Result).BevelOuter := bvLowered;
        TPanel(Result).Caption := '';
        TPanel(Result).AutoSize := False;
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), TWinControl(Result));
      end;
    'scroll':
      begin
        Result := TScrollBox.Create(FWindow);
        TScrollBox(Result).Parent := AParent;
        TScrollBox(Result).Height := 240;
        for I := 0 to N.ChildCount - 1 do
          Make(N.Child(I), TWinControl(Result)).Align := alTop;
      end;
    'tabs':
      begin
        Pg := TPageControl.Create(FWindow);
        Pg.Parent := AParent;
        Pg.Height := 260;
        Result := Pg;
        Pg.OnChange := @CtlChange;
        for I := 0 to N.ChildCount - 1 do
        begin
          Ts := Pg.AddTabSheet;
          Ts.Caption := PlainCaption(N.Child(I).Attr('label'));
          P := MakeBox(N.Child(I), Ts, 1);
          P.Align := alTop;
          Make(N.Child(I), P);
        end;
      end;
    'tab':
      begin
        // children of a tab go straight into the sheet's box
        for I := 0 to N.ChildCount - 1 do Make(N.Child(I), AParent);
        Exit(AParent);
      end;
    'label':
      begin
        Result := TLabel.Create(FWindow);
        TLabel(Result).Parent := AParent;
        TLabel(Result).ShowAccelChar := False;
        TLabel(Result).WordWrap := N.Attr('wrap') = 'true';
      end;
    'separator':
      begin
        Result := TBevel.Create(FWindow);
        TBevel(Result).Parent := AParent;
        TBevel(Result).Shape := bsTopLine;
        TBevel(Result).Height := 6;
      end;
    'button':
      begin
        Result := TButton.Create(FWindow);
        TButton(Result).Parent := AParent;
        TButton(Result).OnClick := @CtlClick;
        TButton(Result).AutoSize := True;
      end;
    'progress':
      begin
        Result := TProgressBar.Create(FWindow);
        TProgressBar(Result).Parent := AParent;
        TProgressBar(Result).Height := 16;
      end;
    'image':
      begin
        Result := TImage.Create(FWindow);
        TImage(Result).Parent := AParent;
        TImage(Result).Width := StrToIntDef(N.Attr('width'), 160);
        TImage(Result).Height := StrToIntDef(N.Attr('height'), 120);
        TImage(Result).Center := True;
        TImage(Result).Proportional := N.Attr('fit', 'contain') <> 'none';
        TImage(Result).Stretch := N.Attr('fit', 'contain') <> 'none';
        TImage(Result).OnMouseUp := @ImageClick;
      end;
    'link':
      begin
        Result := TLabel.Create(FWindow);
        TLabel(Result).Parent := AParent;
        TLabel(Result).ShowAccelChar := False;
        TLabel(Result).Font.Color := clBlue;
        TLabel(Result).Font.Style := [fsUnderline];
        TLabel(Result).Cursor := crHandPoint;
        TLabel(Result).OnClick := @LinkClick;
      end;
  else
    Result := MakeInput(N, AParent, Outer);
  end;
  if Outer = nil then Outer := Result;
  // keyless images still need a key to receive their picture; '#' can never
  // appear in a provider's id, so this cannot collide
  if (N.Key = '') and (N.Tag = 'image') then
    N.SetAttr('id', '#img' + IntToStr(FKeys.Count));
  if N.Key <> '' then Register(N.Key, Result, Outer);
  WriteNode(N, Result, Outer);
end;

procedure TRuiRenderer.Build(ASession: TRuiSession);
var
  Title: TLabel;
  Body: TPanel;
  I: Integer;
  F: TRuiField;
  N: TRuiNode;
begin
  Clear;
  FSession := ASession;
  FUpdating := True;
  try
    FWindow := TPanel.Create(nil);
    FWindow.Parent := FHost;
    FWindow.Align := alTop;
    FWindow.AutoSize := True;
    FWindow.BevelOuter := bvNone;
    FWindow.Caption := '';
    FWindow.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
    FWindow.ChildSizing.ControlsPerLine := 1;
    FWindow.ChildSizing.LeftRightSpacing := 12;
    FWindow.ChildSizing.TopBottomSpacing := 10;
    FWindow.ChildSizing.VerticalSpacing := 8;
    FWindow.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
    Title := TLabel.Create(FWindow);
    FTitle := Title;
    Title.Parent := FWindow;
    Title.ShowAccelChar := False;
    Title.Caption := FSession.Doc.Root.Attr('title');
    Title.Font.Style := [fsBold];
    Title.Font.Size := 13;
    for I := 0 to FSession.Doc.Root.ChildCount - 1 do
      Make(FSession.Doc.Root.Child(I), FWindow);
    // SPEC 5: fields not placed in the layout get their default widget
    Body := nil;
    for I := 0 to FSession.Doc.FieldCount - 1 do
    begin
      F := FSession.Doc.Field(I);
      if (F.FieldType = 'hidden') or ((F.FieldType <> 'fixed') and FSession.Doc.IsPlaced(F.VarName)) then
        Continue;
      if Body = nil then
      begin
        Body := TPanel.Create(FWindow);
        Body.Parent := FWindow;
        Body.BevelOuter := bvNone;
        Body.Caption := '';
        Body.AutoSize := True;
        Body.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
        Body.ChildSizing.ControlsPerLine := 1;
        Body.ChildSizing.VerticalSpacing := 6;
        Body.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
      end;
      if F.FieldType = 'fixed' then
      begin
        N := TRuiNode.Create('label');
        N.SetAttr('text', F.Value);
        FExtra.Add(N);
        Make(N, Body);
      end
      else
      begin
        N := TRuiNode.Create(DefaultWidget(F.FieldType));
        N.SetAttr('var', F.VarName);
        FExtra.Add(N);
        Make(N, Body);
      end;
    end;
  finally
    FUpdating := False;
  end;
  Relayout;
end;

procedure TRuiRenderer.WriteControl(const Key: string);
var
  I, J: Integer;
  N: TRuiNode;
begin
  I := FKeys.IndexOf(Key);
  if I < 0 then Exit;
  N := FSession.Doc.WidgetByKey(Key);
  if N = nil then
    for J := 0 to FExtra.Count - 1 do
      if TRuiNode(FExtra[J]).Key = Key then N := TRuiNode(FExtra[J]);
  if N <> nil then
    WriteNode(N, TControl(FKeys.Objects[I]), TControl(FBoxes.Objects[I]));
end;

procedure TRuiRenderer.WriteNode(N: TRuiNode; C, Outer: TControl);
var
  J: Integer;
  F: TRuiField;
  Was: Boolean;
  Key: string;
begin
  Key := N.Key;
  F := nil;
  if N.HasAttr('var') then F := FSession.Doc.FieldByVar(N.Attr('var'));
  Was := FUpdating;
  FUpdating := True;
  try
    ApplyCommon(N, C, Outer);
    ApplyGeometry(N, Outer);
    if C is TLabel then
    begin
      if (F <> nil) and (F.FieldType = 'fixed') then TLabel(C).Caption := F.Value
      else TLabel(C).Caption := N.Attr('text');
      if N.Tag = 'label' then
        case N.Attr('style', 'normal') of
          'heading': begin TLabel(C).Font.Style := [fsBold]; TLabel(C).Font.Size := 16; end;
          'small': TLabel(C).Font.Size := 8;
          'mono': TLabel(C).Font.Name := 'Monospace';
        else
          begin TLabel(C).Font.Style := []; TLabel(C).Font.Size := 0; end;
        end;
    end
    else if C is TButton then
    begin
      TButton(C).Caption := PlainCaption(N.Attr('text'));
      if N.Attr('style') = 'primary' then TButton(C).Font.Style := [fsBold]
      else if N.Attr('style') = 'danger' then TButton(C).Font.Color := clMaroon;
    end
    else if C is TProgressBar then
    begin
      TProgressBar(C).Min := StrToIntDef(N.Attr('min'), 0);
      TProgressBar(C).Max := StrToIntDef(N.Attr('max'), 100);
      if N.Attr('value') = '' then TProgressBar(C).Style := pbstMarquee
      else
      begin
        TProgressBar(C).Style := pbstNormal;
        TProgressBar(C).Position := Round(StrToFloatDef(N.Attr('value'), 0));
      end;
    end
    else if C is TImage then
    begin
      if Assigned(FOnImage) and (N.Attr('src') <> '') then FOnImage(Self, Key, N.Attr('src'));
    end
    else if F <> nil then
    begin
      if C is TEdit then
      begin
        if TEdit(C).Text <> F.Value then TEdit(C).Text := F.Value;
      end
      else if C is TMemo then
      begin
        if TMemo(C).Lines.Text <> F.Values.Text then TMemo(C).Lines.Assign(F.Values);
      end
      else if C is TSpinEdit then
        TSpinEdit(C).Value := StrToIntDef(F.Value, 0)
      else if C is TFloatSpinEdit then
        TFloatSpinEdit(C).Value := StrToFloatDef(F.Value, 0)
      else if C is TTrackBar then
        TTrackBar(C).Position := StrToIntDef(F.Value, TTrackBar(C).Min)
      else if C is TCheckBox then
      begin
        TCheckBox(C).Caption := PlainCaption(N.Attr('text', F.LabelText));   // text is patchable
        TCheckBox(C).Checked := (F.Value = '1') or (F.Value = 'true');
      end
      else if C is TToggleBox then
      begin
        TToggleBox(C).Caption := PlainCaption(N.Attr('text', F.LabelText));
        TToggleBox(C).Checked := (F.Value = '1') or (F.Value = 'true');
      end
      else if C is TComboBox then
      begin
        TComboBox(C).Items.Assign(F.OptLabels);
        TComboBox(C).ItemIndex := F.OptValues.IndexOf(F.Value);
        if (TComboBox(C).ItemIndex < 0) and (TComboBox(C).Style = csDropDown) then
          TComboBox(C).Text := F.Value;
      end
      else if C is TRadioGroup then
      begin
        TRadioGroup(C).Items.Assign(F.OptLabels);
        TRadioGroup(C).ItemIndex := F.OptValues.IndexOf(F.Value);
      end
      else if C is TCheckListBox then
      begin
        TCheckListBox(C).Items.Assign(F.OptLabels);
        for J := 0 to F.OptValues.Count - 1 do
          TCheckListBox(C).Checked[J] := F.Values.IndexOf(F.OptValues[J]) >= 0;
      end
      else if C is TListBox then
      begin
        TListBox(C).Items.Assign(F.OptLabels);
        for J := 0 to F.OptValues.Count - 1 do
          TListBox(C).Selected[J] := F.Values.IndexOf(F.OptValues[J]) >= 0;
      end;
    end;
  finally
    FUpdating := Was;
  end;
end;

procedure TRuiRenderer.ReadControl(const Key: string);
var
  I, J: Integer;
  C: TControl;
  N: TRuiNode;
  F: TRuiField;
begin
  I := FKeys.IndexOf(Key);
  if I < 0 then Exit;
  C := TControl(FKeys.Objects[I]);
  N := FSession.Doc.WidgetByKey(Key);
  if N = nil then
    for J := 0 to FExtra.Count - 1 do
      if TRuiNode(FExtra[J]).Key = Key then N := TRuiNode(FExtra[J]);
  if (N = nil) or not N.HasAttr('var') then Exit;
  F := FSession.Doc.FieldByVar(N.Attr('var'));
  if (F = nil) or (F.FieldType = 'fixed') then Exit;
  if C is TEdit then F.SetValue(TEdit(C).Text)
  else if C is TMemo then F.Values.Assign(TMemo(C).Lines)
  else if C is TSpinEdit then F.SetValue(IntToStr(TSpinEdit(C).Value))
  else if C is TFloatSpinEdit then F.SetValue(FloatToStr(TFloatSpinEdit(C).Value))
  else if C is TTrackBar then F.SetValue(IntToStr(TTrackBar(C).Position))
  else if C is TCheckBox then F.SetValue(IntToStr(Ord(TCheckBox(C).Checked)))
  else if C is TToggleBox then F.SetValue(IntToStr(Ord(TToggleBox(C).Checked)))
  else if C is TComboBox then
  begin
    if TComboBox(C).ItemIndex >= 0 then F.SetValue(F.OptValues[TComboBox(C).ItemIndex])
    else F.SetValue(TComboBox(C).Text);
  end
  else if C is TRadioGroup then
  begin
    if TRadioGroup(C).ItemIndex >= 0 then F.SetValue(F.OptValues[TRadioGroup(C).ItemIndex]);
  end
  else if C is TCheckListBox then
  begin
    F.Values.Clear;
    for J := 0 to TCheckListBox(C).Items.Count - 1 do
      if TCheckListBox(C).Checked[J] then F.Values.Add(F.OptValues[J]);
  end
  else if C is TListBox then
  begin
    F.Values.Clear;
    for J := 0 to TListBox(C).Items.Count - 1 do
      if TListBox(C).Selected[J] then F.Values.Add(F.OptValues[J]);
  end;
  FSession.MarkDirty(F.VarName);
end;

procedure TRuiRenderer.Fire(const Key: string; IsRelease: Boolean);
var
  N: TRuiNode;
  Trig: string;
begin
  N := FSession.Doc.WidgetByKey(Key);
  if (N = nil) or (N.Attr('event') = '') or not Assigned(FOnEvent) then Exit;
  Trig := N.Attr('trigger', DefaultTrigger(N.Tag));
  if IsRelease and (Trig <> 'release') then Exit;
  if (not IsRelease) and (Trig <> 'change') then Exit;
  FOnEvent(Self, Key, N.Attr('event'), '', Trig = 'change');
end;

procedure TRuiRenderer.CtlChange(Sender: TObject);
var
  K: string;
begin
  if FUpdating or (FSession = nil) then Exit;
  K := KeyOf(Sender);
  if K = '' then Exit;
  ReadControl(K);
  Fire(K, False);
end;

procedure TRuiRenderer.CtlClick(Sender: TObject);
var
  K: string;
  N: TRuiNode;
begin
  if FUpdating or (FSession = nil) then Exit;
  K := KeyOf(Sender);
  N := FSession.Doc.WidgetByKey(K);
  if (N = nil) or (N.Attr('event') = '') then Exit;
  if (N.Attr('confirm') <> '') and
     (MessageDlg(N.Attr('confirm'), mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  if Assigned(FOnEvent) then FOnEvent(Self, K, N.Attr('event'), '', False);
end;

procedure TRuiRenderer.CtlRelease(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if FUpdating or (FSession = nil) then Exit;
  Fire(KeyOf(Sender), True);
end;

procedure TRuiRenderer.CtlKeyUp(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if FUpdating or (FSession = nil) then Exit;
  Fire(KeyOf(Sender), True);
end;

procedure TRuiRenderer.CtlKeyPress(Sender: TObject; var Key: Char);
var
  K: string;
  N: TRuiNode;
begin
  if (Key <> #13) or (FSession = nil) then Exit;
  K := KeyOf(Sender);
  N := FSession.Doc.WidgetByKey(K);
  if (N <> nil) and (N.Attr('event') <> '') and (N.Attr('trigger') = 'enter')
     and Assigned(FOnEvent) then
  begin
    ReadControl(K);
    FOnEvent(Self, K, N.Attr('event'), '', False);
    Key := #0;
  end;
end;

procedure TRuiRenderer.ImageClick(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  K: string;
  N: TRuiNode;
begin
  if FSession = nil then Exit;
  K := KeyOf(Sender);
  N := FSession.Doc.WidgetByKey(K);
  if (N <> nil) and (N.Attr('event') <> '') and Assigned(FOnEvent) then
    FOnEvent(Self, K, N.Attr('event'), IntToStr(X) + ',' + IntToStr(Y), False);
end;

procedure TRuiRenderer.LinkClick(Sender: TObject);
var
  N: TRuiNode;
begin
  if FSession = nil then Exit;
  N := FSession.Doc.WidgetByKey(KeyOf(Sender));
  if N = nil then Exit;
  // SPEC 9.2: nothing is opened without the user's confirmation
  if MessageDlg('Open this link?' + LineEnding + N.Attr('href'), mtConfirmation,
       [mbYes, mbNo], 0) = mrYes then
    OpenURL(N.Attr('href'));
end;

procedure TRuiRenderer.Refresh(Keys: TStrings);
var
  I: Integer;
  N: TRuiNode;
begin
  if FSession = nil then Exit;
  for I := 0 to Keys.Count - 1 do
  begin
    if (Keys[I] = FSession.Doc.Root.Key) and (FTitle <> nil) then
      FTitle.Caption := FSession.Doc.Root.Attr('title');
    WriteControl(Keys[I]);
    // a field var may be shown by a widget keyed by its id
    N := FSession.Doc.WidgetByKey(Keys[I]);
    if N = nil then Continue;
  end;
end;

procedure TRuiRenderer.SetImage(const Key: string; Pic: TPicture);
var
  I: Integer;
begin
  I := FKeys.IndexOf(Key);
  if (I >= 0) and (FKeys.Objects[I] is TImage) then
    TImage(FKeys.Objects[I]).Picture.Assign(Pic);
end;

function TRuiRenderer.IsFocused(const Key: string): Boolean;
var
  I: Integer;
begin
  I := FKeys.IndexOf(Key);
  Result := (I >= 0) and (FKeys.Objects[I] is TWinControl)
    and TWinControl(FKeys.Objects[I]).Focused;
end;

procedure TRuiRenderer.Relayout;
var
  I: Integer;
  P: TPanel;
  Tall: Boolean;
begin
  // orient="auto": stack vertically while the window is taller than wide
  Tall := FHost.ClientHeight > FHost.ClientWidth;
  for I := 0 to FAutoBoxes.Count - 1 do
  begin
    P := TPanel(FAutoBoxes[I]);
    if Tall then P.ChildSizing.ControlsPerLine := 1
    else P.ChildSizing.ControlsPerLine := Max(1, P.ControlCount);
  end;
end;

procedure TRuiRenderer.HostResize(Sender: TObject);
begin
  Relayout;
end;

end.
