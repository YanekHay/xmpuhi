{ Parse and validate <ui> and <patch> (SPEC 5, 6, 7.3, 9.1). No LCL.

  Everything is checked before anything is returned: a rejected UI is never
  partly rendered. Errors raise ERuiReject with a short reason. }
unit ruiparser;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, DOM, XMLRead, ruimodel;

const
  MAX_UI_BYTES = 64 * 1024;
  MAX_DEPTH = 16;
  MAX_WIDGETS = 500;
  MAX_FIELDS = 200;
  MAX_OPTIONS = 500;
  MAX_TEXT = 1024;
  MAX_VALUE = 64 * 1024;
  MAX_PATCH_OPS = 200;
  MAX_CANVAS = 4096;             // canvas size and child positions, in pixels

type
  ERuiReject = class(Exception);

  { Optional widget sets the client advertised (SPEC 4.3). }
  TRuiFeatures = set of (rfTable, rfChart, rfMedia, rfRemoteMedia, rfUpload, rfCanvas);

function ParseUI(const XML: string; Features: TRuiFeatures = []): TRuiDoc;
function ParsePatch(const XML: string; Doc: TRuiDoc): TRuiPatch;
function ParseUIElement(E: TDOMElement; Features: TRuiFeatures; const RawSize: Integer): TRuiDoc;
function ParsePatchElement(E: TDOMElement; Doc: TRuiDoc): TRuiPatch;

function LoadXML(const XML: string): TXMLDocument;
function IsValidKey(const K: string): Boolean;
function UriAllowed(const Uri: string; Features: TRuiFeatures; IsLink: Boolean): Boolean;
function DefaultWidget(const FieldType: string): string;

implementation

const
  COMMON_ATTRS = ',id,visible,enabled,hint,expand,';
  CONTAINERS = ',window,vbox,hbox,grid,group,tabs,tab,scroll,canvas,';
  GEOMETRY = ',x,y,w,h,';         // only on direct children of <canvas>
  DISPLAY = ',label,separator,button,progress,image,link,';
  INPUTS = ',edit,password,textarea,spin,slider,date,time,datetime,checkbox,switch,'
         + 'dropdown,combo,radio,listbox,checklist,jid,jidlist,';
  FIELD_TYPES = ',boolean,fixed,hidden,jid-multi,jid-single,list-multi,list-single,'
              + 'text-multi,text-private,text-single,';
  TEXT_ATTRS = ',text,label,hint,title,alt,placeholder,confirm,';
  PATCH_ATTRS = ',text,title,label,visible,enabled,hint,style,value,min,max,src,alt,'
              + 'x,y,w,h,width,height,';

function InList(const S, List: string): Boolean;
begin
  Result := (S <> '') and (Pos(',' + S + ',', List) > 0);
end;

function Reject(const Msg: string): ERuiReject;
begin
  Result := ERuiReject.Create(Msg);
end;

function U8(const S: DOMString): string;
begin
  Result := UTF8Encode(S);
end;

function TextLen(const S: string): Integer;
begin
  Result := Length(UTF8Decode(S));
end;

function IsValidKey(const K: string): Boolean;
var
  I: Integer;
begin
  Result := (Length(K) >= 1) and (Length(K) <= 64);
  if not Result then Exit;
  for I := 1 to Length(K) do
    if not (K[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', '-']) then
      Exit(False);
end;

function UriAllowed(const Uri: string; Features: TRuiFeatures; IsLink: Boolean): Boolean;
var
  L: string;
begin
  L := LowerCase(Uri);
  if IsLink then
    Result := (Pos('xmpp:', L) = 1) or (Pos('https:', L) = 1)
  else
    Result := ((Pos('cid:', L) = 1) and (Length(L) > 4))
      or ((rfRemoteMedia in Features) and (Pos('https:', L) = 1));
end;

function DefaultWidget(const FieldType: string): string;
begin
  case FieldType of
    'text-single': Result := 'edit';
    'text-private': Result := 'password';
    'text-multi': Result := 'textarea';
    'boolean': Result := 'checkbox';
    'list-single': Result := 'dropdown';
    'list-multi': Result := 'checklist';
    'jid-single': Result := 'jid';
    'jid-multi': Result := 'jidlist';
    'fixed': Result := 'label';
  else
    Result := '';
  end;
end;

function LoadXML(const XML: string): TXMLDocument;
var
  St: TStringStream;
begin
  // no DTDs, entities or processing instructions from the network
  if (Pos('<!', XML) > 0) or (Pos('<?', XML) > 0) then
    raise Reject('DTD, entity or processing instruction');
  St := TStringStream.Create(XML);
  try
    try
      ReadXMLFile(Result, St);
    except
      on E: Exception do
        raise Reject('malformed XML: ' + E.Message);
    end;
  finally
    St.Free;
  end;
end;

function Elements(N: TDOMNode): TFPList;
var
  C: TDOMNode;
begin
  Result := TFPList.Create;
  C := N.FirstChild;
  while C <> nil do
  begin
    if C.NodeType = ELEMENT_NODE then
      Result.Add(C)
    else if (C.NodeType = TEXT_NODE) and (Trim(U8(C.NodeValue)) <> '') then
    begin
      Result.Free;
      raise Reject('unexpected text in <' + U8(N.NodeName) + '>');
    end;
    C := C.NextSibling;
  end;
end;

function TextOf(N: TDOMNode): string;
begin
  Result := U8(N.TextContent);
end;

function FirstChildNamed(N: TDOMNode; const Name: string): TDOMElement;
var
  C: TDOMNode;
begin
  C := N.FirstChild;
  while C <> nil do
  begin
    if (C.NodeType = ELEMENT_NODE) and (U8(C.NodeName) = Name) then
      Exit(TDOMElement(C));
    C := C.NextSibling;
  end;
  Result := nil;
end;

procedure CheckText(const Name, Value: string);
begin
  if TextLen(Value) > MAX_TEXT then
    raise Reject('attribute ' + Name + ' longer than 1024 characters');
end;

{ ---- fields ------------------------------------------------------------- }

procedure ReadValueOptions(E: TDOMElement; F: TRuiField; AllowOptions: Boolean);
var
  C: TDOMNode;
  N, V: string;
  Ve: TDOMElement;
begin
  C := E.FirstChild;
  while C <> nil do
  begin
    if C.NodeType = ELEMENT_NODE then
    begin
      N := U8(C.NodeName);
      if N = 'value' then
      begin
        V := TextOf(C);
        if Length(V) > MAX_VALUE then raise Reject('field value over 64 KiB');
        F.Values.Add(V);
      end
      else if (N = 'option') and AllowOptions then
      begin
        Ve := FirstChildNamed(C, 'value');
        if Ve = nil then raise Reject('option without value');
        CheckText('label', U8(TDOMElement(C).GetAttribute('label')));
        F.OptLabels.Add(U8(TDOMElement(C).GetAttribute('label')));
        F.OptValues.Add(TextOf(Ve));
        if F.OptValues.Count > MAX_OPTIONS then raise Reject('more than 500 options');
      end
      else if N = 'validate' then
      begin
        F.Datatype := U8(TDOMElement(C).GetAttribute('datatype'));
        F.IsOpen := FirstChildNamed(C, 'open') <> nil;
        Ve := FirstChildNamed(C, 'range');
        if Ve <> nil then
        begin
          F.RangeMin := U8(Ve.GetAttribute('min'));
          F.RangeMax := U8(Ve.GetAttribute('max'));
        end;
      end
      else if (N = 'desc') or (N = 'required') or (N = 'media') then
        // allowed, ignored
      else
        raise Reject('unknown element <' + N + '> in field');
    end;
    C := C.NextSibling;
  end;
end;

function ReadField(E: TDOMElement): TRuiField;
begin
  Result := TRuiField.Create;
  try
    Result.VarName := U8(E.GetAttribute('var'));
    Result.FieldType := U8(E.GetAttribute('type'));
    if Result.FieldType = '' then Result.FieldType := 'text-single';
    Result.LabelText := U8(E.GetAttribute('label'));
    CheckText('label', Result.LabelText);
    if not InList(Result.FieldType, FIELD_TYPES) then
      raise Reject('unknown field type ' + Result.FieldType);
    if (Result.FieldType <> 'fixed') and not IsValidKey(Result.VarName) then
      raise Reject('invalid field var "' + Result.VarName + '"');
    ReadValueOptions(E, Result, True);
  except
    Result.Free;
    raise;
  end;
end;

{ ---- layout ------------------------------------------------------------- }

function AllowedAttrs(const Tag: string): string;
begin
  case Tag of
    'window': Result := ',title,';
    'vbox': Result := ',spacing,';
    'hbox': Result := ',spacing,orient,';
    'grid': Result := ',columns,';
    'group', 'tab': Result := ',label,';
    'tabs': Result := ',event,';
    'scroll', 'separator': Result := ',';
    'canvas': Result := ',width,height,';
    'label': Result := ',text,style,wrap,var,';
    'button': Result := ',text,event,style,confirm,';
    'progress': Result := ',value,min,max,';
    'image': Result := ',src,alt,width,height,fit,event,';
    'link': Result := ',text,href,';
    'edit': Result := ',var,text,event,maxlength,placeholder,trigger,';
    'password': Result := ',var,text,event,maxlength,trigger,';
    'textarea': Result := ',var,text,event,rows,maxlength,trigger,';
    'spin', 'slider': Result := ',var,text,event,step,trigger,';
    'combo': Result := ',var,text,event,maxlength,trigger,';
    'radio': Result := ',var,text,event,columns,trigger,';
    'listbox': Result := ',var,text,event,rows,trigger,';
  else
    Result := ',var,text,event,trigger,';
  end;
end;

function IsNumber(const S: string): Boolean;
var
  FS: TFormatSettings;
  D: Double;
begin
  FS := DefaultFormatSettings;
  FS.DecimalSeparator := '.';
  Result := (S <> '') and TryStrToFloat(S, D, FS);
end;

procedure CheckEnum(const Tag, Name, Value: string);
var
  Ok: Boolean;
begin
  Ok := True;
  case Name of
    'visible', 'enabled', 'expand', 'wrap':
      Ok := InList(Value, ',true,false,');
    'style':
      if Tag = 'label' then Ok := InList(Value, ',normal,heading,small,mono,')
      else if Tag = 'button' then Ok := InList(Value, ',normal,primary,danger,')
      else Ok := False;
    'orient': Ok := InList(Value, ',horizontal,auto,');
    'fit': Ok := InList(Value, ',contain,cover,none,');
    'trigger':
      case Tag of
        'edit': Ok := InList(Value, ',none,enter,change,');
        'password': Ok := InList(Value, ',none,');
        'textarea': Ok := InList(Value, ',none,change,');
        'slider': Ok := InList(Value, ',release,change,');
      else
        Ok := Value = 'change';
      end;
    'columns', 'rows', 'maxlength', 'width', 'height', 'spacing':
      Ok := (StrToIntDef(Value, -1) >= 0) and (StrToIntDef(Value, -1) <= 100000);
    'value':                       // progress: empty = indeterminate
      Ok := (Value = '') or IsNumber(Value);
    'min', 'max', 'step':
      Ok := IsNumber(Value);
    'x', 'y':
      Ok := (StrToIntDef(Value, -1) >= 0) and (StrToIntDef(Value, -1) <= MAX_CANVAS);
    'w', 'h':
      Ok := (StrToIntDef(Value, -1) >= 1) and (StrToIntDef(Value, -1) <= MAX_CANVAS);
  end;
  if (Tag = 'canvas') and ((Name = 'width') or (Name = 'height')) then
    Ok := (StrToIntDef(Value, -1) >= 1) and (StrToIntDef(Value, -1) <= MAX_CANVAS);
  if (Name = 'columns') and (Tag = 'grid') then
    Ok := (StrToIntDef(Value, 0) >= 1) and (StrToIntDef(Value, 0) <= 12);
  if not Ok then
    raise Reject('bad value "' + Value + '" for ' + Tag + '/@' + Name);
end;

procedure CheckBinding(const Tag: string; F: TRuiField);
var
  T, D: string;
  Ok: Boolean;
begin
  T := F.FieldType;
  D := F.Datatype;
  case Tag of
    'edit': Ok := T = 'text-single';
    'password': Ok := T = 'text-private';
    'textarea': Ok := T = 'text-multi';
    'spin': Ok := (T = 'text-single') and ((D = 'xs:integer') or (D = 'xs:decimal'));
    'slider': Ok := (T = 'text-single') and (D = 'xs:integer')
                    and (F.RangeMin <> '') and (F.RangeMax <> '');
    'date': Ok := (T = 'text-single') and (D = 'xs:date');
    'time': Ok := (T = 'text-single') and (D = 'xs:time');
    'datetime': Ok := (T = 'text-single') and (D = 'xs:dateTime');
    'checkbox', 'switch': Ok := T = 'boolean';
    'dropdown', 'radio': Ok := T = 'list-single';
    'combo': Ok := (T = 'list-single') and F.IsOpen;
    'listbox': Ok := (T = 'list-single') or (T = 'list-multi');
    'checklist': Ok := T = 'list-multi';
    'jid': Ok := T = 'jid-single';
    'jidlist': Ok := T = 'jid-multi';
    'label': Ok := T = 'fixed';
  else
    Ok := False;
  end;
  if not Ok then
    raise Reject('widget ' + Tag + ' cannot show a ' + T + ' field ' + F.VarName);
end;

type
  TBuildCtx = record
    Doc: TRuiDoc;
    Keys: TStringList;
    Widgets: Integer;
    Features: TRuiFeatures;
  end;

function BuildNode(E: TDOMElement; Depth: Integer; var Ctx: TBuildCtx; AParent: TRuiNode): TRuiNode;
var
  Tag, N, V, Allowed: string;
  I: Integer;
  Kids: TFPList;
  F: TRuiField;
begin
  Tag := U8(E.NodeName);
  if Depth > MAX_DEPTH then raise Reject('layout deeper than 16');
  Inc(Ctx.Widgets);
  if Ctx.Widgets > MAX_WIDGETS then raise Reject('more than 500 widgets');
  if InList(Tag, ',table,chart,audio,video,file,')
     or ((Tag = 'canvas') and not (rfCanvas in Ctx.Features)) then
    raise Reject('optional widget <' + Tag + '> was not advertised');
  if not (InList(Tag, CONTAINERS) or InList(Tag, DISPLAY) or InList(Tag, INPUTS)) then
    raise Reject('unknown element <' + Tag + '>');
  if (Tag = 'window') <> (Depth = 1) then
    raise Reject('<window> must be the single root');
  if (Tag = 'tab') <> ((AParent <> nil) and (AParent.Tag = 'tabs')) then
    raise Reject('<tab> belongs directly inside <tabs>');

  Result := TRuiNode.Create(Tag);
  Result.Parent := AParent;
  try
    Allowed := AllowedAttrs(Tag);
    for I := 0 to E.Attributes.Length - 1 do
    begin
      N := U8(E.Attributes[I].NodeName);
      V := U8(E.Attributes[I].NodeValue);
      if (N = 'xmlns') then Continue;
      if InList(N, GEOMETRY) then
      begin
        if (AParent = nil) or (AParent.Tag <> 'canvas') then
          raise Reject(Tag + '/@' + N + ' outside a <canvas>');
      end
      else if not (InList(N, COMMON_ATTRS) or InList(N, Allowed)) then
        raise Reject('unknown attribute ' + Tag + '/@' + N);
      if InList(N, TEXT_ATTRS) then CheckText(N, V);
      CheckEnum(Tag, N, V);
      if (N = 'id') or (N = 'var') then
      begin
        if not IsValidKey(V) then raise Reject('invalid ' + N + ' "' + V + '"');
        if Ctx.Keys.IndexOf(V) >= 0 then raise Reject('duplicate id/var "' + V + '"');
        Ctx.Keys.Add(V);
      end;
      if (N = 'src') and not UriAllowed(V, Ctx.Features, False) then
        raise Reject('URI scheme not allowed: ' + V);
      if (N = 'href') and not UriAllowed(V, Ctx.Features, True) then
        raise Reject('URI scheme not allowed: ' + V);
      Result.Attrs.Add(N + #1 + V);
    end;

    if (AParent <> nil) and (AParent.Tag = 'canvas')
       and not (Result.HasAttr('x') and Result.HasAttr('y')) then
      raise Reject('<' + Tag + '> in a <canvas> needs x and y');
    if (Tag = 'canvas') and not (Result.HasAttr('width') and Result.HasAttr('height')) then
      raise Reject('<canvas> needs width and height');
    if InList(Tag, INPUTS) and not Result.HasAttr('var') then
      raise Reject('<' + Tag + '> needs var');
    if Result.HasAttr('var') then
    begin
      F := Ctx.Doc.FieldByVar(Result.Attr('var'));
      if F = nil then raise Reject('var "' + Result.Attr('var') + '" has no field');
      CheckBinding(Tag, F);
    end;
    if ((Result.HasAttr('event') and not Result.HasAttr('var')) or (Tag = 'button'))
      and not Result.HasAttr('id') then
      raise Reject('<' + Tag + '> sends events and needs an id');

    Kids := Elements(E);
    try
      if (Kids.Count > 0) and not InList(Tag, CONTAINERS) then
        raise Reject('<' + Tag + '> cannot have children');
      if (Tag = 'scroll') and (Kids.Count > 1) then
        raise Reject('<scroll> holds one child');
      if (Tag = 'window') and (Kids.Count <> 1) then
        raise Reject('<window> holds one child');
      for I := 0 to Kids.Count - 1 do
        Result.Children.Add(BuildNode(TDOMElement(Kids[I]), Depth + 1, Ctx, Result));
    finally
      Kids.Free;
    end;
  except
    Result.Free;
    raise;
  end;
end;

function ParseUIElement(E: TDOMElement; Features: TRuiFeatures; const RawSize: Integer): TRuiDoc;
var
  Doc: TRuiDoc;
  X, Lay: TDOMElement;
  Kids: TFPList;
  I: Integer;
  F: TRuiField;
  Ctx: TBuildCtx;
  C: TDOMNode;
  Keys: TStringList;
begin
  if RawSize > MAX_UI_BYTES then raise Reject('UI larger than 64 KiB');
  if U8(E.NodeName) <> 'ui' then raise Reject('not a <ui>');
  Doc := TRuiDoc.Create;
  Keys := TStringList.Create;
  try
    Doc.Node := U8(E.GetAttribute('node'));
    Doc.Session := U8(E.GetAttribute('session'));
    Doc.Rev := StrToIntDef(U8(E.GetAttribute('rev')), 0);
    Doc.Struct := StrToIntDef(U8(E.GetAttribute('struct')), 0);
    if (Doc.Session = '') or not IsValidKey(Doc.Session) then raise Reject('bad session id');
    if (Doc.Rev < 1) or (Doc.Struct < 1) or (Doc.Struct > Doc.Rev) then
      raise Reject('bad rev/struct');

    X := nil;
    Lay := nil;
    Kids := Elements(E);
    try
      for I := 0 to Kids.Count - 1 do
      begin
        C := TDOMNode(Kids[I]);
        if U8(C.NodeName) = 'x' then
        begin
          if X <> nil then raise Reject('more than one <x>');
          X := TDOMElement(C);
        end
        else if U8(C.NodeName) = 'layout' then
        begin
          if Lay <> nil then raise Reject('more than one <layout>');
          Lay := TDOMElement(C);
        end
        else
          raise Reject('unknown element <' + U8(C.NodeName) + '> in <ui>');
      end;
    finally
      Kids.Free;
    end;
    if (X = nil) or (U8(X.GetAttribute('type')) <> 'form') then
      raise Reject('missing <x type="form">');
    if Lay = nil then raise Reject('missing <layout>');

    // fields
    C := X.FirstChild;
    while C <> nil do
    begin
      if C.NodeType = ELEMENT_NODE then
      begin
        if U8(C.NodeName) = 'title' then
        begin
          Doc.Title := TextOf(C);
          CheckText('title', Doc.Title);
        end
        else if U8(C.NodeName) = 'field' then
        begin
          F := ReadField(TDOMElement(C));
          Doc.Fields.Add(F);
          if Doc.Fields.Count > MAX_FIELDS then raise Reject('more than 200 fields');
          if F.FieldType <> 'fixed' then
          begin
            if Keys.IndexOf(F.VarName) >= 0 then raise Reject('duplicate field ' + F.VarName);
            Keys.Add(F.VarName);
          end;
        end
        else if (U8(C.NodeName) <> 'instructions') then
          raise Reject('unknown element <' + U8(C.NodeName) + '> in form');
      end;
      C := C.NextSibling;
    end;

    // layout
    Kids := Elements(Lay);
    try
      if (Kids.Count <> 1) or (U8(TDOMNode(Kids[0]).NodeName) <> 'window') then
        raise Reject('<layout> must hold exactly one <window>');
      Ctx.Doc := Doc;
      Ctx.Keys := TStringList.Create;
      Ctx.Widgets := 0;
      Ctx.Features := Features;
      try
        // field vars and widget ids share one namespace: a var may appear on
        // one widget only, and no id may equal a var
        Doc.Root := BuildNode(TDOMElement(Kids[0]), 1, Ctx, nil);
        for I := 0 to Ctx.Keys.Count - 1 do
          if (Keys.IndexOf(Ctx.Keys[I]) >= 0) and
             (Doc.WidgetByKey(Ctx.Keys[I]).Attr('var') <> Ctx.Keys[I]) then
            raise Reject('id "' + Ctx.Keys[I] + '" collides with a field var');
      finally
        Ctx.Keys.Free;
      end;
    finally
      Kids.Free;
    end;
    for I := 0 to Doc.FieldCount - 1 do
      if (Doc.Field(I).FieldType = 'hidden') and Doc.IsPlaced(Doc.Field(I).VarName) then
        raise Reject('hidden field placed in layout');
    Doc.Root.SetAttr('title', Doc.Root.Attr('title', Doc.Title));
    Result := Doc;
  except
    Doc.Free;
    Keys.Free;
    raise;
  end;
  Keys.Free;
end;

function ParseUI(const XML: string; Features: TRuiFeatures): TRuiDoc;
var
  D: TXMLDocument;
begin
  if Length(XML) > MAX_UI_BYTES then raise Reject('UI larger than 64 KiB');
  D := LoadXML(XML);
  try
    Result := ParseUIElement(D.DocumentElement, Features, Length(XML));
  finally
    D.Free;
  end;
end;

{ ---- patch -------------------------------------------------------------- }

function ParsePatchElement(E: TDOMElement; Doc: TRuiDoc): TRuiPatch;
var
  P: TRuiPatch;
  Op: TRuiOp;
  Kids: TFPList;
  I, J: Integer;
  C: TDOMElement;
  N, V, Nm: string;
  F: TRuiField;
  W: TRuiNode;
begin
  if U8(E.NodeName) <> 'patch' then raise Reject('not a <patch>');
  P := TRuiPatch.Create;
  try
    P.Session := U8(E.GetAttribute('session'));
    P.Rev := StrToIntDef(U8(E.GetAttribute('rev')), 0);
    if P.Rev < 1 then raise Reject('bad rev');
    Kids := Elements(E);
    try
      if Kids.Count > MAX_PATCH_OPS then raise Reject('more than 200 patch operations');
      for I := 0 to Kids.Count - 1 do
      begin
        C := TDOMElement(Kids[I]);
        N := U8(C.NodeName);
        if (N = 'set') and C.HasAttribute('id') then
        begin
          Op := TRuiOp.Create(okSetAttrs);
          P.Ops.Add(Op);
          Op.Target := U8(C.GetAttribute('id'));
          W := nil;
          if Doc <> nil then W := Doc.WidgetByKey(Op.Target);
          if (Doc <> nil) and (W = nil) then raise Reject('patch for unknown id ' + Op.Target);
          for J := 0 to C.Attributes.Length - 1 do
          begin
            Nm := U8(C.Attributes[J].NodeName);
            V := U8(C.Attributes[J].NodeValue);
            if (Nm = 'id') or (Nm = 'xmlns') then Continue;
            if not InList(Nm, PATCH_ATTRS) then
              raise Reject('patch may not set ' + Nm);
            if (W <> nil) and InList(Nm, GEOMETRY)
               and ((W.Parent = nil) or (W.Parent.Tag <> 'canvas')) then
              raise Reject('patch sets ' + Nm + ' outside a <canvas>');
            if (W <> nil) and ((Nm = 'width') or (Nm = 'height')) and (W.Tag <> 'canvas') then
              raise Reject('patch may not set ' + Nm + ' on <' + W.Tag + '>');
            if InList(Nm, TEXT_ATTRS) then CheckText(Nm, V);
            if W <> nil then CheckEnum(W.Tag, Nm, V);
            if (Nm = 'src') and not UriAllowed(V, [], False) then
              raise Reject('URI scheme not allowed: ' + V);
            Op.Attrs.Add(Nm + #1 + V);
          end;
        end
        else if (N = 'set') and C.HasAttribute('var') then
        begin
          Op := TRuiOp.Create(okSetValues);
          P.Ops.Add(Op);
          Op.Target := U8(C.GetAttribute('var'));
          if (Doc <> nil) and (Doc.FieldByVar(Op.Target) = nil) then
            raise Reject('patch for unknown field ' + Op.Target);
          F := TRuiField.Create;
          try
            ReadValueOptions(C, F, False);
            Op.Values.Assign(F.Values);
          finally
            F.Free;
          end;
        end
        else if N = 'options' then
        begin
          Op := TRuiOp.Create(okOptions);
          P.Ops.Add(Op);
          Op.Target := U8(C.GetAttribute('var'));
          if (Doc <> nil) and (Doc.FieldByVar(Op.Target) = nil) then
            raise Reject('options for unknown field ' + Op.Target);
          F := TRuiField.Create;
          try
            ReadValueOptions(C, F, True);
            Op.OptLabels.Assign(F.OptLabels);
            Op.OptValues.Assign(F.OptValues);
          finally
            F.Free;
          end;
        end
        else if N = 'note' then
        begin
          Op := TRuiOp.Create(okNote);
          P.Ops.Add(Op);
          Op.NoteType := U8(C.GetAttribute('type'));
          if Op.NoteType = '' then Op.NoteType := 'info';
          if not InList(Op.NoteType, ',info,warn,error,') then
            raise Reject('bad note type');
          Op.NoteText := TextOf(C);
          CheckText('note', Op.NoteText);
        end
        else
          raise Reject('unknown patch operation <' + N + '>');
      end;
    finally
      Kids.Free;
    end;
    Result := P;
  except
    P.Free;
    raise;
  end;
end;

function ParsePatch(const XML: string; Doc: TRuiDoc): TRuiPatch;
var
  D: TXMLDocument;
begin
  if Length(XML) > MAX_UI_BYTES then raise Reject('patch larger than 64 KiB');
  D := LoadXML(XML);
  try
    Result := ParsePatchElement(D.DocumentElement, Doc);
  finally
    D.Free;
  end;
end;

end.
