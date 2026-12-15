{ The designer: build a UI for one contact by hand. Every change goes live:
  the provider (ruiprovider) pushes it to the contact's open session.

  - Palette (left): add a widget.
  - Canvas (middle): drag a widget to move it, drag the blue corner grip to
    resize it. Arrow keys nudge (Shift: 10 px), Delete removes.
  - Properties (right): window title, canvas size, and the selected widget's
    text, position, size, value, range, options, enabled and visible.
  - Activity (bottom): who opened the UI and what they clicked or typed.

  The canvas shows previews drawn by hand, not live controls, so a click
  always means "select" and never presses the button being designed. }
unit designform;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Spin, LCLType,
  Math, ruidesign, ruiprovider;

type
  TDesignForm = class;

  { One widget on the design canvas. }
  TDesignProxy = class(TCustomControl)
  private
    FForm: TDesignForm;
    FDragging, FResizing: Boolean;
    FDownX, FDownY: Integer;     // mouse position in the canvas at mouse-down
    FStart: TRect;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    Item: TDesignItem;
    Selected: Boolean;
  end;

  TDesignForm = class(TForm)
  private
    FProvider: TRuiProvider;
    FBare: string;
    FDesign: TDesign;
    FHost: TScrollBox;
    FSurface: TPanel;
    FSel: TDesignProxy;
    FUpdating: Boolean;
    FViewers: TLabel;
    FActivity: TMemo;
    // properties
    FTitleEd: TEdit;
    FCanvasW, FCanvasH: TSpinEdit;
    FIdLbl: TLabel;
    FTextEd, FValueEd, FOptionsEd: TEdit;
    FXs, FYs, FWs, FHs, FMinS, FMaxS: TSpinEdit;
    FEnabledCb, FVisibleCb: TCheckBox;
    FDeleteBtn, FLiveBtn: TButton;
    FOnLiveView: TNotifyEvent;
    function AddRow(AParent: TWinControl; const ACaption: string; C: TControl): TControl;
    function NewSpin(AParent: TWinControl; const ACaption: string; AMin, AMax: Integer): TSpinEdit;
    procedure PaletteClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure LiveClick(Sender: TObject);
    procedure SurfaceDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure FrameChange(Sender: TObject);
    procedure PropChange(Sender: TObject);
    procedure FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure FormClosing(Sender: TObject; var CloseAction: TCloseAction);
    function ProxyOf(It: TDesignItem): TDesignProxy;
    procedure Rebuild;
    procedure LoadProps;
  public
    constructor CreateFor(AOwner: TComponent; AProvider: TRuiProvider; const ABare: string);
    procedure Select(P: TDesignProxy);
    procedure Edited;            // something changed: save + push (merged by the provider)
    procedure ItemMoved(P: TDesignProxy);
    function AddItem(const AKind: string): TDesignItem;
    procedure Activity(const S: string);
    procedure UpdateViewers;
    { The design was replaced (file edited by hand): the proxies' items are gone. }
    procedure Reloaded;
    property Bare: string read FBare;
    { "Open live view" pressed (Sender = this form). }
    property OnLiveView: TNotifyEvent read FOnLiveView write FOnLiveView;
  end;

implementation

const
  GRID = 4;
  GRIP = 9;
  KIND_TITLES: array[0..7] of string = (
    'Label', 'Button', 'Text field', 'Text area', 'Checkbox', 'Slider', 'Progress bar', 'Dropdown');

function Snap(V: Integer): Integer;
begin
  Result := (V div GRID) * GRID;
end;

{ TDesignProxy }

procedure TDesignProxy.Paint;
var
  R: TRect;
  Cv: TCanvas;
  Mid, Kx, Lo, Hi, Pos: Integer;
  Txt: string;
  Pts: array[0..2] of TPoint;
begin
  Cv := Canvas;
  R := ClientRect;
  Cv.Font.Color := clBlack;
  if not Item.Enabled then Cv.Font.Color := clGray;
  Cv.Brush.Style := bsSolid;
  Cv.Pen.Style := psSolid;
  Cv.Pen.Color := clGray;
  Cv.Pen.Width := 1;
  Lo := Item.MinV;
  Hi := Max(Item.MaxV, Lo + 1);
  case Item.Kind of
    'label':
      begin
        Cv.Brush.Color := clWhite;
        Cv.FillRect(R);
        Cv.TextOut(2, (Height - Cv.TextHeight('Ag')) div 2, Item.Text);
      end;
    'button':
      begin
        Cv.Brush.Color := $00E8E8E8;
        Cv.RoundRect(R.Left, R.Top, R.Right, R.Bottom, 6, 6);
        Cv.TextOut((Width - Cv.TextWidth(Item.Text)) div 2,
          (Height - Cv.TextHeight('Ag')) div 2, Item.Text);
      end;
    'edit', 'textarea', 'dropdown':
      begin
        Cv.Brush.Color := clWhite;
        Cv.Rectangle(R);
        Txt := Item.Value;
        if (Item.Kind = 'edit') and (Txt = '') then
        begin
          Txt := Item.Text;                       // placeholder
          Cv.Font.Color := clGray;
        end;
        if Item.Kind = 'textarea' then Txt := StringReplace(Txt, #10, ' / ', [rfReplaceAll]);
        Cv.TextOut(5, Min(5, (Height - Cv.TextHeight('Ag')) div 2), Txt);
        if Item.Kind = 'dropdown' then
        begin
          Cv.Brush.Color := clGray;
          Mid := Height div 2;
          Pts[0] := Point(Width - 16, Mid - 3);
          Pts[1] := Point(Width - 6, Mid - 3);
          Pts[2] := Point(Width - 11, Mid + 3);
          Cv.Polygon(Pts);
        end;
      end;
    'checkbox':
      begin
        Cv.Brush.Color := clWhite;
        Cv.FillRect(R);
        Mid := (Height - 14) div 2;
        Cv.Rectangle(2, Mid, 16, Mid + 14);
        if (Item.Value = '1') or (Item.Value = 'true') then
        begin
          Cv.Pen.Width := 2;
          Cv.Pen.Color := clBlack;
          Cv.Line(5, Mid + 7, 8, Mid + 11);
          Cv.Line(8, Mid + 11, 14, Mid + 3);
          Cv.Pen.Width := 1;
        end;
        Cv.TextOut(22, (Height - Cv.TextHeight('Ag')) div 2, Item.Text);
      end;
    'slider':
      begin
        Cv.Brush.Color := clWhite;
        Cv.FillRect(R);
        Mid := Height div 2;
        Cv.Pen.Color := clGray;
        Cv.Line(6, Mid, Width - 6, Mid);
        Pos := EnsureRange(StrToIntDef(Item.Value, Lo), Lo, Hi);
        Kx := 6 + Round((Width - 12) * (Pos - Lo) / (Hi - Lo));
        Cv.Brush.Color := $00C08040;
        Cv.Ellipse(Kx - 6, Mid - 6, Kx + 6, Mid + 6);
      end;
    'progress':
      begin
        Cv.Brush.Color := clWhite;
        Cv.Rectangle(R);
        Pos := EnsureRange(StrToIntDef(Item.Value, Lo), Lo, Hi);
        Cv.Brush.Color := $00C08040;
        Cv.FillRect(Rect(1, 1, 1 + Round((Width - 2) * (Pos - Lo) / (Hi - Lo)), Height - 1));
      end;
  end;
  if not Item.Visible then
  begin
    // hidden for the viewer; the designer still sees where it is
    Cv.Brush.Style := bsClear;
    Cv.Pen.Style := psDash;
    Cv.Pen.Color := clRed;
    Cv.Rectangle(R);
    Cv.Pen.Style := psSolid;
  end;
  if Selected then
  begin
    Cv.Brush.Style := bsClear;
    Cv.Pen.Color := $00D07010;
    Cv.Pen.Width := 2;
    Cv.Rectangle(1, 1, Width, Height);
    Cv.Brush.Style := bsSolid;
    Cv.Brush.Color := $00D07010;
    Cv.FillRect(Rect(Width - GRIP, Height - GRIP, Width, Height));
    Cv.Pen.Width := 1;
  end;
end;

procedure TDesignProxy.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseDown(Button, Shift, X, Y);
  if Button <> mbLeft then Exit;
  FForm.Select(Self);
  FDownX := Left + X;
  FDownY := Top + Y;
  FStart := BoundsRect;
  FResizing := (X >= Width - GRIP - 2) and (Y >= Height - GRIP - 2);
  FDragging := not FResizing;
end;

procedure TDesignProxy.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  Dx, Dy, CW, CH: Integer;
begin
  inherited MouseMove(Shift, X, Y);
  if (X >= Width - GRIP - 2) and (Y >= Height - GRIP - 2) then Cursor := crSizeNWSE
  else Cursor := crSizeAll;
  if not (FDragging or FResizing) then Exit;
  Dx := Left + X - FDownX;
  Dy := Top + Y - FDownY;
  CW := Parent.ClientWidth;
  CH := Parent.ClientHeight;
  if FDragging then
  begin
    Item.X := EnsureRange(Snap(FStart.Left + Dx), 0, Max(0, CW - Item.W));
    Item.Y := EnsureRange(Snap(FStart.Top + Dy), 0, Max(0, CH - Item.H));
  end
  else
  begin
    Item.W := EnsureRange(Snap(FStart.Right - FStart.Left + Dx), 16, Max(16, CW - Item.X));
    Item.H := EnsureRange(Snap(FStart.Bottom - FStart.Top + Dy), 12, Max(12, CH - Item.Y));
  end;
  FForm.ItemMoved(Self);
end;

procedure TDesignProxy.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited MouseUp(Button, Shift, X, Y);
  FDragging := False;
  FResizing := False;
end;

{ TDesignForm }

function TDesignForm.AddRow(AParent: TWinControl; const ACaption: string; C: TControl): TControl;
var
  L: TLabel;
begin
  L := TLabel.Create(Self);
  L.Parent := AParent;
  L.Caption := ACaption;
  L.Layout := tlCenter;
  C.Parent := AParent;
  Result := C;
end;

function TDesignForm.NewSpin(AParent: TWinControl; const ACaption: string; AMin, AMax: Integer): TSpinEdit;
begin
  Result := TSpinEdit.Create(Self);
  Result.MinValue := AMin;
  Result.MaxValue := AMax;
  AddRow(AParent, ACaption, Result);
end;

constructor TDesignForm.CreateFor(AOwner: TComponent; AProvider: TRuiProvider; const ABare: string);
var
  Palette, Props, Frame, Sel: TPanel;
  B: TButton;
  L: TLabel;
  I: Integer;
begin
  inherited CreateNew(AOwner);
  FProvider := AProvider;
  FBare := LowerCase(ABare);
  FDesign := FProvider.DesignFor(FBare, True);
  Caption := 'Design a UI for ' + FBare;
  Width := 1000;
  Height := 680;
  Position := poMainFormCenter;
  KeyPreview := True;
  OnKeyDown := @FormKey;
  OnClose := @FormClosing;

  // palette
  Palette := TPanel.Create(Self);
  Palette.Parent := Self;
  Palette.Align := alLeft;
  Palette.Width := 130;
  Palette.BevelOuter := bvNone;
  Palette.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Palette.ChildSizing.ControlsPerLine := 1;
  Palette.ChildSizing.LeftRightSpacing := 8;
  Palette.ChildSizing.TopBottomSpacing := 8;
  Palette.ChildSizing.VerticalSpacing := 4;
  Palette.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  L := TLabel.Create(Self);
  L.Parent := Palette;
  L.Caption := 'Add';
  L.Font.Style := [fsBold];
  for I := Low(DESIGN_KINDS) to High(DESIGN_KINDS) do
  begin
    B := TButton.Create(Self);
    B.Parent := Palette;
    B.Caption := KIND_TITLES[I];
    B.Hint := DESIGN_KINDS[I];
    B.OnClick := @PaletteClick;
  end;

  // activity
  FActivity := TMemo.Create(Self);
  FActivity.Parent := Self;
  FActivity.Align := alBottom;
  FActivity.Height := 120;
  FActivity.ReadOnly := True;
  FActivity.ScrollBars := ssAutoVertical;
  FActivity.Font.Name := 'Monospace';
  FActivity.Font.Size := 8;

  // properties
  Props := TPanel.Create(Self);
  Props.Parent := Self;
  Props.Align := alRight;
  Props.Width := 250;
  Props.BevelOuter := bvNone;
  FViewers := TLabel.Create(Self);
  FViewers.Parent := Props;
  FViewers.Align := alTop;
  FViewers.BorderSpacing.Around := 8;
  FViewers.Font.Style := [fsBold];

  FLiveBtn := TButton.Create(Self);
  FLiveBtn.Parent := Props;
  FLiveBtn.Align := alTop;
  FLiveBtn.Top := 30;
  FLiveBtn.BorderSpacing.Around := 8;
  FLiveBtn.Caption := 'Open live view';
  FLiveBtn.OnClick := @LiveClick;

  Frame := TPanel.Create(Self);
  Frame.Parent := Props;
  Frame.Align := alTop;
  Frame.Top := 80;
  Frame.AutoSize := True;
  Frame.BevelOuter := bvNone;
  Frame.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Frame.ChildSizing.ControlsPerLine := 2;
  Frame.ChildSizing.LeftRightSpacing := 8;
  Frame.ChildSizing.TopBottomSpacing := 4;
  Frame.ChildSizing.HorizontalSpacing := 6;
  Frame.ChildSizing.VerticalSpacing := 4;
  Frame.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  FTitleEd := TEdit.Create(Self);
  AddRow(Frame, 'Title', FTitleEd);
  FCanvasW := NewSpin(Frame, 'Canvas width', 100, 4096);
  FCanvasH := NewSpin(Frame, 'Canvas height', 60, 4096);

  Sel := TPanel.Create(Self);
  Sel.Parent := Props;
  Sel.Align := alTop;
  Sel.Top := 240;
  Sel.AutoSize := True;
  Sel.BevelOuter := bvNone;
  Sel.ChildSizing.Layout := cclLeftToRightThenTopToBottom;
  Sel.ChildSizing.ControlsPerLine := 2;
  Sel.ChildSizing.LeftRightSpacing := 8;
  Sel.ChildSizing.TopBottomSpacing := 10;
  Sel.ChildSizing.HorizontalSpacing := 6;
  Sel.ChildSizing.VerticalSpacing := 4;
  Sel.ChildSizing.EnlargeHorizontal := crsHomogenousChildResize;
  FIdLbl := TLabel.Create(Self);
  FIdLbl.Font.Style := [fsBold];
  AddRow(Sel, 'Selected', FIdLbl);
  FTextEd := TEdit.Create(Self);
  AddRow(Sel, 'Text', FTextEd);
  FXs := NewSpin(Sel, 'X', 0, 4096);
  FYs := NewSpin(Sel, 'Y', 0, 4096);
  FWs := NewSpin(Sel, 'Width', 16, 4096);
  FHs := NewSpin(Sel, 'Height', 12, 4096);
  FValueEd := TEdit.Create(Self);
  AddRow(Sel, 'Value', FValueEd);
  FMinS := NewSpin(Sel, 'Min', -100000, 100000);
  FMaxS := NewSpin(Sel, 'Max', -100000, 100000);
  FOptionsEd := TEdit.Create(Self);
  FOptionsEd.Hint := 'comma-separated';
  FOptionsEd.ShowHint := True;
  AddRow(Sel, 'Options', FOptionsEd);
  FEnabledCb := TCheckBox.Create(Self);
  FEnabledCb.Caption := 'enabled';
  AddRow(Sel, '', FEnabledCb);
  FVisibleCb := TCheckBox.Create(Self);
  FVisibleCb.Caption := 'visible';
  AddRow(Sel, '', FVisibleCb);
  FDeleteBtn := TButton.Create(Self);
  FDeleteBtn.Caption := 'Delete widget';
  FDeleteBtn.OnClick := @DeleteClick;
  AddRow(Sel, '', FDeleteBtn);

  FTitleEd.OnChange := @FrameChange;
  FCanvasW.OnChange := @FrameChange;
  FCanvasH.OnChange := @FrameChange;
  FTextEd.OnChange := @PropChange;
  FValueEd.OnChange := @PropChange;
  FOptionsEd.OnChange := @PropChange;
  FXs.OnChange := @PropChange;
  FYs.OnChange := @PropChange;
  FWs.OnChange := @PropChange;
  FHs.OnChange := @PropChange;
  FMinS.OnChange := @PropChange;
  FMaxS.OnChange := @PropChange;
  FEnabledCb.OnChange := @PropChange;
  FVisibleCb.OnChange := @PropChange;

  // canvas
  FHost := TScrollBox.Create(Self);
  FHost.Parent := Self;
  FHost.Align := alClient;
  FHost.Color := $00EFEFEF;
  FSurface := TPanel.Create(Self);
  FSurface.Parent := FHost;
  FSurface.Left := 16;
  FSurface.Top := 16;
  FSurface.BevelOuter := bvNone;
  FSurface.Color := clWhite;
  FSurface.Caption := '';
  FSurface.OnMouseDown := @SurfaceDown;

  Rebuild;
  UpdateViewers;
end;

procedure TDesignForm.FormClosing(Sender: TObject; var CloseAction: TCloseAction);
begin
  // the design stays served after the window closes
  CloseAction := caFree;
end;

function TDesignForm.ProxyOf(It: TDesignItem): TDesignProxy;
var
  I: Integer;
begin
  for I := 0 to FSurface.ControlCount - 1 do
    if (FSurface.Controls[I] is TDesignProxy) and (TDesignProxy(FSurface.Controls[I]).Item = It) then
      Exit(TDesignProxy(FSurface.Controls[I]));
  Result := nil;
end;

procedure TDesignForm.Rebuild;
var
  I: Integer;
  P: TDesignProxy;
  SelId: string;
begin
  SelId := '';
  if FSel <> nil then SelId := FSel.Item.Id;
  FSel := nil;
  for I := FSurface.ControlCount - 1 downto 0 do
    FSurface.Controls[I].Free;
  FSurface.SetBounds(16, 16, FDesign.Width, FDesign.Height);
  for I := 0 to FDesign.Count - 1 do
  begin
    P := TDesignProxy.Create(Self);
    P.FForm := Self;
    P.Item := FDesign.Item(I);
    P.Parent := FSurface;
    P.SetBounds(P.Item.X, P.Item.Y, P.Item.W, P.Item.H);
    if P.Item.Id = SelId then FSel := P;
  end;
  if FSel <> nil then FSel.Selected := True;
  LoadProps;
end;

procedure TDesignForm.Select(P: TDesignProxy);
begin
  if FSel = P then Exit;
  if FSel <> nil then
  begin
    FSel.Selected := False;
    FSel.Invalidate;
  end;
  FSel := P;
  if P <> nil then
  begin
    P.Selected := True;
    P.BringToFront;            // the viewer draws in document order; only the preview moves up
    P.Invalidate;
  end;
  LoadProps;
end;

procedure TDesignForm.LoadProps;
var
  It: TDesignItem;
  K: string;
begin
  FUpdating := True;
  try
    FTitleEd.Text := FDesign.Title;
    FCanvasW.Value := FDesign.Width;
    FCanvasH.Value := FDesign.Height;
    It := nil;
    if FSel <> nil then It := FSel.Item;
    K := '';
    if It <> nil then K := It.Kind;
    if It = nil then FIdLbl.Caption := '(click a widget)' else FIdLbl.Caption := It.Id;
    FTextEd.Enabled := (K = 'label') or (K = 'button') or (K = 'checkbox') or (K = 'edit');
    FValueEd.Enabled := (It <> nil) and (It.IsInput or (K = 'progress'));
    FMinS.Enabled := (K = 'slider') or (K = 'progress');
    FMaxS.Enabled := FMinS.Enabled;
    FOptionsEd.Enabled := K = 'dropdown';
    FXs.Enabled := It <> nil;
    FYs.Enabled := It <> nil;
    FWs.Enabled := It <> nil;
    FHs.Enabled := It <> nil;
    FEnabledCb.Enabled := It <> nil;
    FVisibleCb.Enabled := It <> nil;
    FDeleteBtn.Enabled := It <> nil;
    if It = nil then Exit;
    FTextEd.Text := It.Text;
    FValueEd.Text := StringReplace(It.Value, #10, '\n', [rfReplaceAll]);
    FOptionsEd.Text := It.Options;
    FXs.Value := It.X;
    FYs.Value := It.Y;
    FWs.Value := It.W;
    FHs.Value := It.H;
    FMinS.Value := It.MinV;
    FMaxS.Value := It.MaxV;
    FEnabledCb.Checked := It.Enabled;
    FVisibleCb.Checked := It.Visible;
  finally
    FUpdating := False;
  end;
end;

procedure TDesignForm.Edited;
begin
  FProvider.Changed(FBare);
end;

procedure TDesignForm.ItemMoved(P: TDesignProxy);
begin
  P.SetBounds(P.Item.X, P.Item.Y, P.Item.W, P.Item.H);
  P.Invalidate;
  FUpdating := True;
  try
    FXs.Value := P.Item.X;
    FYs.Value := P.Item.Y;
    FWs.Value := P.Item.W;
    FHs.Value := P.Item.H;
  finally
    FUpdating := False;
  end;
  Edited;
end;

function TDesignForm.AddItem(const AKind: string): TDesignItem;
var
  N: Integer;
begin
  // cascade new widgets so they do not land on top of each other
  N := FDesign.Count mod 8;
  Result := FDesign.Add(AKind, 16 + N * 12, 16 + N * 36);
  Result.X := Min(Result.X, Max(0, FDesign.Width - Result.W));
  Result.Y := Min(Result.Y, Max(0, FDesign.Height - Result.H));
  Rebuild;
  Select(ProxyOf(Result));
  Edited;
end;

procedure TDesignForm.PaletteClick(Sender: TObject);
begin
  AddItem(TButton(Sender).Hint);
end;

procedure TDesignForm.DeleteClick(Sender: TObject);
begin
  if FSel = nil then Exit;
  FDesign.Remove(FSel.Item.Id);
  FSel := nil;
  Rebuild;
  Edited;
end;

procedure TDesignForm.LiveClick(Sender: TObject);
begin
  if Assigned(FOnLiveView) then FOnLiveView(Self);
end;

procedure TDesignForm.SurfaceDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState;
  X, Y: Integer);
begin
  Select(nil);
end;

procedure TDesignForm.FrameChange(Sender: TObject);
begin
  if FUpdating then Exit;
  FDesign.Title := FTitleEd.Text;
  FDesign.Width := FCanvasW.Value;
  FDesign.Height := FCanvasH.Value;
  FSurface.SetBounds(16, 16, FDesign.Width, FDesign.Height);
  Edited;
end;

procedure TDesignForm.PropChange(Sender: TObject);
var
  It: TDesignItem;
  V: string;
begin
  if FUpdating or (FSel = nil) then Exit;
  It := FSel.Item;
  if FTextEd.Enabled then It.Text := FTextEd.Text;
  It.X := FXs.Value;
  It.Y := FYs.Value;
  It.W := FWs.Value;
  It.H := FHs.Value;
  It.Enabled := FEnabledCb.Checked;
  It.Visible := FVisibleCb.Checked;
  if FMinS.Enabled then
  begin
    It.MinV := FMinS.Value;
    It.MaxV := Max(FMaxS.Value, FMinS.Value + 1);
  end;
  if FOptionsEd.Enabled then It.Options := FOptionsEd.Text;
  if FValueEd.Enabled then
  begin
    V := StringReplace(FValueEd.Text, '\n', #10, [rfReplaceAll]);
    // keep values the viewer's widget can show
    case It.Kind of
      'checkbox': if (V = '1') or (LowerCase(V) = 'true') then V := '1' else V := '0';
      'slider', 'progress': V := IntToStr(EnsureRange(StrToIntDef(V, It.MinV), It.MinV, It.MaxV));
    end;
    It.Value := V;
  end;
  FSel.SetBounds(It.X, It.Y, It.W, It.H);
  FSel.Invalidate;
  Edited;
end;

procedure TDesignForm.FormKey(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  Step: Integer;
begin
  // typing in a property box is not a canvas command
  if (FSel = nil) or (ActiveControl is TCustomEdit) then Exit;
  if ssShift in Shift then Step := 10 else Step := 1;
  case Key of
    VK_LEFT: FSel.Item.X := Max(0, FSel.Item.X - Step);
    VK_RIGHT: FSel.Item.X := Min(FDesign.Width - FSel.Item.W, FSel.Item.X + Step);
    VK_UP: FSel.Item.Y := Max(0, FSel.Item.Y - Step);
    VK_DOWN: FSel.Item.Y := Min(FDesign.Height - FSel.Item.H, FSel.Item.Y + Step);
    VK_DELETE:
      begin
        DeleteClick(Self);
        Key := 0;
        Exit;
      end;
  else
    Exit;
  end;
  Key := 0;
  ItemMoved(FSel);
end;

procedure TDesignForm.Reloaded;
var
  I: Integer;
begin
  FSel := nil;
  for I := FSurface.ControlCount - 1 downto 0 do
    FSurface.Controls[I].Free;
  Rebuild;
  Activity('design reloaded from disk');
end;

procedure TDesignForm.Activity(const S: string);
begin
  FActivity.Lines.Add(FormatDateTime('hh:nn:ss ', Now) + S);
end;

procedure TDesignForm.UpdateViewers;
var
  N: Integer;
begin
  N := FProvider.ViewerCount(FBare);
  if N = 0 then FViewers.Caption := 'Not open on ' + FBare + ' yet'
  else FViewers.Caption := 'Live on ' + FBare + ': ' + IntToStr(N) + ' window(s)';
end;

end.
