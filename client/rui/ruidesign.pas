{ A UI designed by hand in the client, for one contact (the provider side of
  the designer). No LCL, no network.

  A design is a list of widgets on one <canvas> (SPEC 6.2, set #canvas).
  ToXML builds the <ui> the viewer gets. DesignDiff turns two versions into
  patch operations: moves, resizes, texts, states and values travel as a
  <patch>; adding or removing a widget, or changing a field definition,
  changes the structure and needs a full <ui>. DesignCheckValues validates
  an event's submitted values (SPEC 10.2 step 5). }
unit ruidesign;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, contnrs, ruimodel;

const
  DESIGN_NODE = 'design';
  DESIGN_KINDS: array[0..7] of string = (
    'label', 'button', 'edit', 'textarea', 'checkbox', 'slider', 'progress', 'dropdown');
  EDIT_MAXLEN = 200;
  TEXTAREA_MAXLEN = 2000;

type
  TDesignItem = class
  public
    Kind, Id: string;
    Text: string;                // label/button/checkbox caption; edit placeholder
    Value: string;               // initial value (inputs, progress)
    Options: string;             // dropdown: comma-separated
    X, Y, W, H: Integer;
    MinV, MaxV: Integer;         // slider, progress
    Enabled, Visible: Boolean;
    constructor Create(const AKind, AId: string);
    procedure Assign(Src: TDesignItem);
    function IsInput: Boolean;
    function EventName: string;  // '' = sends no events
  end;

  TDesign = class
  public
    Title: string;
    Width, Height: Integer;
    Items: TFPObjectList;        // of TDesignItem (owned), in drawing order
    constructor Create;
    destructor Destroy; override;
    function Count: Integer;
    function Item(I: Integer): TDesignItem;
    function Find(const AId: string): TDesignItem;
    function NewId(const AKind: string): string;
    function Add(const AKind: string; AX, AY: Integer): TDesignItem;
    procedure Remove(const AId: string);
    procedure Assign(Src: TDesign);
    { Values: optional overlay var -> value (NameValueSeparator #1), the
      viewer's latest submitted values. }
    function FormXML(Values: TStrings; const FormType: string = 'form'): string;
    function ToXML(const Node, Session: string; Rev, Struct: Integer; Values: TStrings): string;
  end;

{ False when the structure changed (send a full <ui>). Otherwise Ops holds
  the patch operations (may be empty: nothing changed). }
function DesignDiff(Old, New: TDesign; out Ops: string): Boolean;
{ Rebuild a design from a parsed <ui> made by ToXML (saved designs). }
function DesignFromDoc(Doc: TRuiDoc): TDesign;
{ Submitted: var #1 value, one line per submitted field, in order. Returns
  False with the field and the SPEC 8 reason on the first invalid value. }
function DesignCheckValues(D: TDesign; Submitted: TStrings; out BadVar, Reason: string): Boolean;
function OverlayValue(Values: TStrings; const AVar, ADefault: string): string;
{ Set var -> value (an empty value is kept, not removed). }
procedure PutValue(Values: TStrings; const AVar, AValue: string);
{ Drop values that no longer fit the design (widget removed, range or options changed). }
procedure CleanValues(D: TDesign; Values: TStrings);
{ <value/> elements of one input; a textarea has one per line. }
function ValueXML(It: TDesignItem; const V: string): string;
{ Bring Cur to the state of New in place, for a view that must not be rebuilt
  while it is used. Keys of changed widgets are added to Changed. False when
  the structure differs: rebuild from New instead. }
function SyncDoc(Cur, New: TRuiDoc; Changed: TStrings): Boolean;

implementation

function Attr(const Name, Value: string): string;
begin
  Result := ' ' + Name + '="' + XmlEscape(Value) + '"';
end;

function IntAttr(const Name: string; Value: Integer): string;
begin
  Result := ' ' + Name + '="' + IntToStr(Value) + '"';
end;

function OverlayValue(Values: TStrings; const AVar, ADefault: string): string;
var
  I: Integer;
begin
  Result := ADefault;
  if Values = nil then Exit;
  I := Values.IndexOfName(AVar);
  if I >= 0 then Result := Values.ValueFromIndex[I];
end;

procedure PutValue(Values: TStrings; const AVar, AValue: string);
var
  I: Integer;
begin
  I := Values.IndexOfName(AVar);
  if I >= 0 then Values[I] := AVar + #1 + AValue
  else Values.Add(AVar + #1 + AValue);
end;

procedure CleanValues(D: TDesign; Values: TStrings);
var
  I: Integer;
  One: TStringList;
  BadVar, Reason: string;
begin
  One := TStringList.Create;
  One.NameValueSeparator := #1;
  try
    for I := Values.Count - 1 downto 0 do
    begin
      One.Clear;
      One.Add(Values[I]);
      if not DesignCheckValues(D, One, BadVar, Reason) then Values.Delete(I);
    end;
  finally
    One.Free;
  end;
end;

function ValueXML(It: TDesignItem; const V: string): string;
var
  S: string;
  P: Integer;
begin
  if It.Kind <> 'textarea' then Exit('<value>' + XmlEscape(V) + '</value>');
  // split by hand: TStrings.Text would drop an empty last line
  Result := '';
  S := V;
  repeat
    P := Pos(#10, S);
    if P = 0 then Break;
    Result := Result + '<value>' + XmlEscape(Copy(S, 1, P - 1)) + '</value>';
    Delete(S, 1, P);
  until False;
  Result := Result + '<value>' + XmlEscape(S) + '</value>';
end;

function SyncDoc(Cur, New: TRuiDoc; Changed: TStrings): Boolean;

  function SameShape(A, B: TRuiNode): Boolean;
  var
    I: Integer;
  begin
    Result := (A.Tag = B.Tag) and (A.Key = B.Key) and (A.ChildCount = B.ChildCount);
    if Result then
      for I := 0 to A.ChildCount - 1 do
        if not SameShape(A.Child(I), B.Child(I)) then Exit(False);
  end;

  procedure CopyAttrs(A, B: TRuiNode);
  var
    I: Integer;
  begin
    if A.Attrs.Text <> B.Attrs.Text then
    begin
      A.Attrs.Assign(B.Attrs);
      Changed.Add(A.Key);
    end;
    for I := 0 to A.ChildCount - 1 do CopyAttrs(A.Child(I), B.Child(I));
  end;

var
  I: Integer;
  F, G: TRuiField;
begin
  Result := (Cur.Session = New.Session) and (Cur.Struct = New.Struct)
    and (Cur.FieldCount = New.FieldCount) and SameShape(Cur.Root, New.Root);
  if not Result then Exit;
  CopyAttrs(Cur.Root, New.Root);
  for I := 0 to New.FieldCount - 1 do
  begin
    G := New.Field(I);
    F := Cur.FieldByVar(G.VarName);
    if F = nil then Exit(False);
    if F.Values.Text = G.Values.Text then Continue;
    F.Values.Assign(G.Values);
    if Changed.IndexOf(F.VarName) < 0 then Changed.Add(F.VarName);
  end;
  Cur.Rev := New.Rev;
end;

function SplitOptions(const S: string): TStringList;
var
  I: Integer;
begin
  Result := TStringList.Create;
  Result.StrictDelimiter := True;
  Result.Delimiter := ',';
  Result.DelimitedText := S;
  for I := Result.Count - 1 downto 0 do
  begin
    Result[I] := Trim(Result[I]);
    if Result[I] = '' then Result.Delete(I);
  end;
end;

{ TDesignItem }

constructor TDesignItem.Create(const AKind, AId: string);
begin
  Kind := AKind;
  Id := AId;
  Enabled := True;
  Visible := True;
  MinV := 0;
  MaxV := 100;
  W := 120;
  H := 28;
  case Kind of
    'label': begin Text := 'Label'; W := 120; H := 24; end;
    'button': begin Text := 'Button'; W := 100; H := 32; end;
    'edit': begin Text := 'Type here'; W := 180; H := 30; end;
    'textarea': begin W := 220; H := 90; end;
    'checkbox': begin Text := 'Check me'; Value := '0'; W := 150; H := 24; end;
    'slider': begin Value := '50'; W := 200; H := 36; end;
    'progress': begin Value := '30'; W := 200; H := 20; end;
    'dropdown': begin Options := 'One,Two,Three'; Value := 'One'; W := 160; H := 30; end;
  end;
end;

procedure TDesignItem.Assign(Src: TDesignItem);
begin
  Kind := Src.Kind;
  Id := Src.Id;
  Text := Src.Text;
  Value := Src.Value;
  Options := Src.Options;
  X := Src.X;
  Y := Src.Y;
  W := Src.W;
  H := Src.H;
  MinV := Src.MinV;
  MaxV := Src.MaxV;
  Enabled := Src.Enabled;
  Visible := Src.Visible;
end;

function TDesignItem.IsInput: Boolean;
begin
  Result := (Kind = 'edit') or (Kind = 'textarea') or (Kind = 'checkbox')
    or (Kind = 'slider') or (Kind = 'dropdown');
end;

function TDesignItem.EventName: string;
begin
  case Kind of
    'button': Result := 'click';
    // every input reports each change: the designer follows the viewer live
    'edit', 'textarea', 'checkbox', 'slider', 'dropdown': Result := 'change';
  else
    Result := '';
  end;
end;

{ TDesign }

constructor TDesign.Create;
begin
  Items := TFPObjectList.Create(True);
  Title := 'My panel';
  Width := 480;
  Height := 320;
end;

destructor TDesign.Destroy;
begin
  Items.Free;
  inherited;
end;

function TDesign.Count: Integer;
begin
  Result := Items.Count;
end;

function TDesign.Item(I: Integer): TDesignItem;
begin
  Result := TDesignItem(Items[I]);
end;

function TDesign.Find(const AId: string): TDesignItem;
var
  I: Integer;
begin
  for I := 0 to Count - 1 do
    if Item(I).Id = AId then Exit(Item(I));
  Result := nil;
end;

function TDesign.NewId(const AKind: string): string;
var
  N: Integer;
begin
  N := 1;
  // 'win' and 'canvas' are taken by the frame; kind+number never matches them
  while Find(AKind + IntToStr(N)) <> nil do Inc(N);
  Result := AKind + IntToStr(N);
end;

function TDesign.Add(const AKind: string; AX, AY: Integer): TDesignItem;
begin
  Result := TDesignItem.Create(AKind, NewId(AKind));
  Result.X := AX;
  Result.Y := AY;
  Items.Add(Result);
end;

procedure TDesign.Remove(const AId: string);
var
  It: TDesignItem;
begin
  It := Find(AId);
  if It <> nil then Items.Remove(It);
end;

procedure TDesign.Assign(Src: TDesign);
var
  I: Integer;
  It: TDesignItem;
begin
  Title := Src.Title;
  Width := Src.Width;
  Height := Src.Height;
  Items.Clear;
  for I := 0 to Src.Count - 1 do
  begin
    It := TDesignItem.Create(Src.Item(I).Kind, Src.Item(I).Id);
    It.Assign(Src.Item(I));
    Items.Add(It);
  end;
end;

function TDesign.FormXML(Values: TStrings; const FormType: string): string;
var
  I, J: Integer;
  It: TDesignItem;
  V: string;
  L: TStringList;
begin
  Result := '<x xmlns="' + XDATA_NS + '" type="' + FormType + '"><title>'
    + XmlEscape(Title) + '</title>';
  for I := 0 to Count - 1 do
  begin
    It := Item(I);
    if not It.IsInput then Continue;
    V := OverlayValue(Values, It.Id, It.Value);
    // the field label is the stable id; the widget's own text is what the
    // viewer sees, so a new caption is a patch, not a structural change
    Result := Result + '<field var="' + XmlEscape(It.Id) + '"' + Attr('label', It.Id);
    case It.Kind of
      'edit': Result := Result + ' type="text-single">';
      'textarea': Result := Result + ' type="text-multi">';
      'checkbox': Result := Result + ' type="boolean">';
      'slider':
        Result := Result + ' type="text-single"><validate xmlns="http://jabber.org/protocol/xdata-validate"'
          + ' datatype="xs:integer"><range' + IntAttr('min', It.MinV) + IntAttr('max', It.MaxV)
          + '/></validate>';
      'dropdown':
        begin
          Result := Result + ' type="list-single">';
          L := SplitOptions(It.Options);
          try
            for J := 0 to L.Count - 1 do
              Result := Result + '<option' + Attr('label', L[J]) + '><value>'
                + XmlEscape(L[J]) + '</value></option>';
          finally
            L.Free;
          end;
        end;
    end;
    Result := Result + ValueXML(It, V) + '</field>';
  end;
  Result := Result + '</x>';
end;

function WidgetXML(It: TDesignItem): string;
begin
  Result := '<' + It.Kind;
  if It.IsInput then Result := Result + Attr('var', It.Id)
  else Result := Result + Attr('id', It.Id);
  case It.Kind of
    'label', 'button', 'checkbox': Result := Result + Attr('text', It.Text);
    'edit':
      Result := Result + Attr('text', '') + Attr('placeholder', It.Text)
        + IntAttr('maxlength', EDIT_MAXLEN) + ' trigger="change"';
    'textarea':
      Result := Result + Attr('text', '') + IntAttr('maxlength', TEXTAREA_MAXLEN) + ' trigger="change"';
    'slider': Result := Result + Attr('text', '') + ' trigger="change"';
    'dropdown': Result := Result + Attr('text', '');
    'progress':
      Result := Result + Attr('value', It.Value) + IntAttr('min', It.MinV) + IntAttr('max', It.MaxV);
  end;
  if It.EventName <> '' then Result := Result + Attr('event', It.EventName);
  Result := Result + IntAttr('x', It.X) + IntAttr('y', It.Y) + IntAttr('w', It.W) + IntAttr('h', It.H);
  if not It.Enabled then Result := Result + ' enabled="false"';
  if not It.Visible then Result := Result + ' visible="false"';
  Result := Result + '/>';
end;

function TDesign.ToXML(const Node, Session: string; Rev, Struct: Integer; Values: TStrings): string;
var
  I: Integer;
begin
  Result := '<ui xmlns="' + RUI_NS + '"' + Attr('node', Node) + Attr('session', Session)
    + IntAttr('rev', Rev) + IntAttr('struct', Struct) + '>' + FormXML(Values)
    + '<layout><window id="win"' + Attr('title', Title) + '><canvas id="canvas"'
    + IntAttr('width', Width) + IntAttr('height', Height) + '>';
  for I := 0 to Count - 1 do
    Result := Result + WidgetXML(Item(I));
  Result := Result + '</canvas></window></layout></ui>';
end;

{ ---- diff ---------------------------------------------------------------- }

function DesignDiff(Old, New: TDesign; out Ops: string): Boolean;
var
  I: Integer;
  A, B: TDesignItem;
  S: string;
begin
  Ops := '';
  Result := False;
  if Old.Count <> New.Count then Exit;
  for I := 0 to New.Count - 1 do
  begin
    A := Old.Item(I);
    B := New.Item(I);
    if (A.Kind <> B.Kind) or (A.Id <> B.Id) then Exit;
    // field definitions and non-patchable attributes
    if (B.Kind = 'dropdown') and (A.Options <> B.Options) then Exit;
    if (B.Kind = 'slider') and ((A.MinV <> B.MinV) or (A.MaxV <> B.MaxV)) then Exit;
    if (B.Kind = 'edit') and (A.Text <> B.Text) then Exit;   // placeholder
  end;
  Result := True;
  if Old.Title <> New.Title then
    Ops := Ops + '<set id="win"' + Attr('title', New.Title) + '/>';
  if (Old.Width <> New.Width) or (Old.Height <> New.Height) then
    Ops := Ops + '<set id="canvas"' + IntAttr('width', New.Width) + IntAttr('height', New.Height) + '/>';
  for I := 0 to New.Count - 1 do
  begin
    A := Old.Item(I);
    B := New.Item(I);
    S := '';
    if A.X <> B.X then S := S + IntAttr('x', B.X);
    if A.Y <> B.Y then S := S + IntAttr('y', B.Y);
    if A.W <> B.W then S := S + IntAttr('w', B.W);
    if A.H <> B.H then S := S + IntAttr('h', B.H);
    if A.Enabled <> B.Enabled then S := S + Attr('enabled', BoolToStr(B.Enabled, 'true', 'false'));
    if A.Visible <> B.Visible then S := S + Attr('visible', BoolToStr(B.Visible, 'true', 'false'));
    if (A.Text <> B.Text) and ((B.Kind = 'label') or (B.Kind = 'button') or (B.Kind = 'checkbox')) then
      S := S + Attr('text', B.Text);
    if B.Kind = 'progress' then
    begin
      if A.Value <> B.Value then S := S + Attr('value', B.Value);
      if A.MinV <> B.MinV then S := S + IntAttr('min', B.MinV);
      if A.MaxV <> B.MaxV then S := S + IntAttr('max', B.MaxV);
    end;
    // <set id> also reaches an input: its key is its var (SPEC 7.3)
    if S <> '' then Ops := Ops + '<set id="' + XmlEscape(B.Id) + '"' + S + '/>';
    if B.IsInput and (A.Value <> B.Value) then
      Ops := Ops + '<set var="' + XmlEscape(B.Id) + '">' + ValueXML(B, B.Value) + '</set>';
  end;
end;

{ ---- load ---------------------------------------------------------------- }

function DesignFromDoc(Doc: TRuiDoc): TDesign;
var
  Canvas, N: TRuiNode;
  I: Integer;
  It: TDesignItem;
  F: TRuiField;
  J: Integer;
begin
  Result := TDesign.Create;
  try
    Result.Title := Doc.Root.Attr('title', Doc.Title);
    if (Doc.Root.ChildCount <> 1) or (Doc.Root.Child(0).Tag <> 'canvas') then
      raise Exception.Create('not a designed UI (no <canvas>)');
    Canvas := Doc.Root.Child(0);
    Result.Width := StrToIntDef(Canvas.Attr('width'), 480);
    Result.Height := StrToIntDef(Canvas.Attr('height'), 320);
    for I := 0 to Canvas.ChildCount - 1 do
    begin
      N := Canvas.Child(I);
      It := TDesignItem.Create(N.Tag, N.Key);
      Result.Items.Add(It);
      It.X := StrToIntDef(N.Attr('x'), 0);
      It.Y := StrToIntDef(N.Attr('y'), 0);
      It.W := StrToIntDef(N.Attr('w'), It.W);
      It.H := StrToIntDef(N.Attr('h'), It.H);
      It.Enabled := N.Attr('enabled', 'true') = 'true';
      It.Visible := N.Attr('visible', 'true') = 'true';
      if It.Kind = 'edit' then It.Text := N.Attr('placeholder')
      else It.Text := N.Attr('text');
      if It.Kind = 'progress' then
      begin
        It.Value := N.Attr('value');
        It.MinV := StrToIntDef(N.Attr('min'), 0);
        It.MaxV := StrToIntDef(N.Attr('max'), 100);
      end;
      F := Doc.FieldByVar(N.Attr('var'));
      if F <> nil then
      begin
        if It.Kind = 'textarea' then It.Value := TrimRight(F.Values.Text)
        else It.Value := F.Value;
        if It.Kind = 'slider' then
        begin
          It.MinV := StrToIntDef(F.RangeMin, 0);
          It.MaxV := StrToIntDef(F.RangeMax, 100);
        end;
        if It.Kind = 'dropdown' then
        begin
          It.Options := '';
          for J := 0 to F.OptValues.Count - 1 do
          begin
            if J > 0 then It.Options := It.Options + ',';
            It.Options := It.Options + F.OptValues[J];
          end;
        end;
      end;
    end;
  except
    Result.Free;
    raise;
  end;
end;

{ ---- event values (SPEC 10.2 step 5) ------------------------------------ }

function DesignCheckValues(D: TDesign; Submitted: TStrings; out BadVar, Reason: string): Boolean;
var
  I, N: Integer;
  V: string;
  It: TDesignItem;
  Seen, Opts: TStringList;
begin
  Result := False;
  Seen := TStringList.Create;
  try
    for I := 0 to Submitted.Count - 1 do
    begin
      BadVar := Submitted.Names[I];
      V := Submitted.ValueFromIndex[I];
      It := D.Find(BadVar);
      if (It = nil) or not It.IsInput then begin Reason := 'unknown-field'; Exit; end;
      if Seen.IndexOf(BadVar) >= 0 then begin Reason := 'duplicate'; Exit; end;
      Seen.Add(BadVar);
      case It.Kind of
        'edit':
          if Length(UTF8Decode(V)) > EDIT_MAXLEN then begin Reason := 'too-long'; Exit; end;
        'textarea':
          if Length(UTF8Decode(V)) > TEXTAREA_MAXLEN then begin Reason := 'too-long'; Exit; end;
        'checkbox':
          if (V <> '0') and (V <> '1') and (V <> 'true') and (V <> 'false') then
          begin Reason := 'not-boolean'; Exit; end;
        'slider':
          begin
            if not TryStrToInt(V, N) then begin Reason := 'datatype'; Exit; end;
            if (N < It.MinV) or (N > It.MaxV) then begin Reason := 'out-of-range'; Exit; end;
          end;
        'dropdown':
          begin
            Opts := SplitOptions(It.Options);
            try
              if Opts.IndexOf(V) < 0 then begin Reason := 'not-an-option'; Exit; end;
            finally
              Opts.Free;
            end;
          end;
      end;
    end;
    BadVar := '';
    Reason := '';
    Result := True;
  finally
    Seen.Free;
  end;
end;

end.
