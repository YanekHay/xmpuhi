{ Remote-UI document model (SPEC section 5). No LCL. }
unit ruimodel;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, contnrs;

const
  RUI_NS = 'urn:xmpuhi:remote-ui:0';
  XDATA_NS = 'jabber:x:data';

type
  { One layout element (container or widget). }
  TRuiNode = class
  public
    Tag: string;
    Attrs: TStringList;          // Name=Value
    Children: TFPObjectList;     // of TRuiNode (owned)
    Parent: TRuiNode;
    constructor Create(const ATag: string);
    destructor Destroy; override;
    function Attr(const AName: string; const ADefault: string = ''): string;
    function HasAttr(const AName: string): Boolean;
    procedure SetAttr(const AName, AValue: string);
    function Key: string;        // id, else var
    function Child(I: Integer): TRuiNode;
    function ChildCount: Integer;
  end;

  { One XEP-0004 field. }
  TRuiField = class
  public
    VarName, FieldType, LabelText: string;
    Values: TStringList;
    OptLabels, OptValues: TStringList;
    Datatype, RangeMin, RangeMax: string;
    IsOpen: Boolean;
    constructor Create;
    destructor Destroy; override;
    function Value: string;      // first value or ''
    procedure SetValue(const V: string);
  end;

  { A parsed <ui>. }
  TRuiDoc = class
  public
    Node, Session, Title: string;
    Rev, Struct: Integer;
    Fields: TFPObjectList;       // of TRuiField (owned)
    Root: TRuiNode;              // the <window>
    constructor Create;
    destructor Destroy; override;
    function FieldCount: Integer;
    function Field(I: Integer): TRuiField;
    function FieldByVar(const V: string): TRuiField;
    function WidgetByKey(const K: string): TRuiNode;
    function IsPlaced(const V: string): Boolean;
  end;

  TRuiOpKind = (okSetAttrs, okSetValues, okOptions, okNote);

  TRuiOp = class
  public
    Kind: TRuiOpKind;
    Target: string;              // id (okSetAttrs) or var (okSetValues, okOptions)
    Attrs: TStringList;          // okSetAttrs
    Values: TStringList;         // okSetValues
    OptLabels, OptValues: TStringList;  // okOptions
    NoteType, NoteText: string;  // okNote
    constructor Create(AKind: TRuiOpKind);
    destructor Destroy; override;
  end;

  TRuiPatch = class
  public
    Session: string;
    Rev: Integer;
    Ops: TFPObjectList;          // of TRuiOp (owned)
    constructor Create;
    destructor Destroy; override;
    function Op(I: Integer): TRuiOp;
  end;

function XmlEscape(const S: string): string;

implementation

function XmlEscape(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    case S[I] of
      '&': Result := Result + '&amp;';
      '<': Result := Result + '&lt;';
      '>': Result := Result + '&gt;';
      '"': Result := Result + '&quot;';
      '''': Result := Result + '&apos;';
    else
      Result := Result + S[I];
    end;
end;

{ TRuiNode }

constructor TRuiNode.Create(const ATag: string);
begin
  Tag := ATag;
  Attrs := TStringList.Create;
  Attrs.NameValueSeparator := #1;   // values may contain '='
  Children := TFPObjectList.Create(True);
end;

destructor TRuiNode.Destroy;
begin
  Children.Free;
  Attrs.Free;
  inherited;
end;

function TRuiNode.Attr(const AName: string; const ADefault: string): string;
var
  I: Integer;
begin
  I := Attrs.IndexOfName(AName);
  if I < 0 then Result := ADefault else Result := Attrs.ValueFromIndex[I];
end;

function TRuiNode.HasAttr(const AName: string): Boolean;
begin
  Result := Attrs.IndexOfName(AName) >= 0;
end;

procedure TRuiNode.SetAttr(const AName, AValue: string);
var
  I: Integer;
begin
  I := Attrs.IndexOfName(AName);
  if I < 0 then Attrs.Add(AName + #1 + AValue)
  else Attrs[I] := AName + #1 + AValue;
end;

function TRuiNode.Key: string;
begin
  Result := Attr('id');
  if Result = '' then Result := Attr('var');
end;

function TRuiNode.Child(I: Integer): TRuiNode;
begin
  Result := TRuiNode(Children[I]);
end;

function TRuiNode.ChildCount: Integer;
begin
  Result := Children.Count;
end;

{ TRuiField }

constructor TRuiField.Create;
begin
  Values := TStringList.Create;
  OptLabels := TStringList.Create;
  OptValues := TStringList.Create;
end;

destructor TRuiField.Destroy;
begin
  Values.Free;
  OptLabels.Free;
  OptValues.Free;
  inherited;
end;

function TRuiField.Value: string;
begin
  if Values.Count > 0 then Result := Values[0] else Result := '';
end;

procedure TRuiField.SetValue(const V: string);
begin
  Values.Clear;
  Values.Add(V);
end;

{ TRuiDoc }

constructor TRuiDoc.Create;
begin
  Fields := TFPObjectList.Create(True);
end;

destructor TRuiDoc.Destroy;
begin
  Fields.Free;
  Root.Free;
  inherited;
end;

function TRuiDoc.FieldCount: Integer;
begin
  Result := Fields.Count;
end;

function TRuiDoc.Field(I: Integer): TRuiField;
begin
  Result := TRuiField(Fields[I]);
end;

function TRuiDoc.FieldByVar(const V: string): TRuiField;
var
  I: Integer;
begin
  for I := 0 to Fields.Count - 1 do
    if Field(I).VarName = V then Exit(Field(I));
  Result := nil;
end;

function FindKey(N: TRuiNode; const K: string): TRuiNode;
var
  I: Integer;
begin
  if N = nil then Exit(nil);
  if N.Key = K then Exit(N);
  for I := 0 to N.ChildCount - 1 do
  begin
    Result := FindKey(N.Child(I), K);
    if Result <> nil then Exit;
  end;
  Result := nil;
end;

function TRuiDoc.WidgetByKey(const K: string): TRuiNode;
begin
  if K = '' then Exit(nil);
  Result := FindKey(Root, K);
end;

function FindVar(N: TRuiNode; const V: string): Boolean;
var
  I: Integer;
begin
  if N.Attr('var') = V then Exit(True);
  for I := 0 to N.ChildCount - 1 do
    if FindVar(N.Child(I), V) then Exit(True);
  Result := False;
end;

function TRuiDoc.IsPlaced(const V: string): Boolean;
begin
  Result := (Root <> nil) and FindVar(Root, V);
end;

{ TRuiOp }

constructor TRuiOp.Create(AKind: TRuiOpKind);
begin
  Kind := AKind;
  Attrs := TStringList.Create;
  Attrs.NameValueSeparator := #1;
  Values := TStringList.Create;
  OptLabels := TStringList.Create;
  OptValues := TStringList.Create;
end;

destructor TRuiOp.Destroy;
begin
  Attrs.Free;
  Values.Free;
  OptLabels.Free;
  OptValues.Free;
  inherited;
end;

{ TRuiPatch }

constructor TRuiPatch.Create;
begin
  Ops := TFPObjectList.Create(True);
end;

destructor TRuiPatch.Destroy;
begin
  Ops.Free;
  inherited;
end;

function TRuiPatch.Op(I: Integer): TRuiOp;
begin
  Result := TRuiOp(Ops[I]);
end;

end.
