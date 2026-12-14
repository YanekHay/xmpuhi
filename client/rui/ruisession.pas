{ One open remote UI (SPEC 7): revision rules, dirty fields, event queue.
  No LCL, no network: the owner sends what BuildEvent returns and feeds
  replies and pushes back in. }
unit ruisession;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, contnrs, ruimodel;

type
  TRevAction = (raApply, raIgnore, raRefetch);

  TFocusQuery = function(const Key: string): Boolean of object;

  TPendingEvent = class
    Source, Name, Value: string;
    Merge: Boolean;              // a 'change' event: later ones replace it
  end;

  TRuiSession = class
  private
    FDoc: TRuiDoc;
    FDirty: TStringList;
    FQueue: TFPObjectList;
    FInFlight: Boolean;
    FFocused: TFocusQuery;
  public
    Provider: string;            // full JID
    Node: string;
    Notes: TStringList;          // type=text from the last applied patch
    constructor Create(const AProvider: string; ADoc: TRuiDoc);
    destructor Destroy; override;

    function CheckRev(NewRev: Integer): TRevAction;
    { Takes ownership of NewDoc when it returns raApply. }
    function ApplyUI(NewDoc: TRuiDoc): TRevAction;
    { Returns raApply when applied. Changed keys (ids and vars) are added to Changed. }
    function ApplyPatch(P: TRuiPatch; Changed: TStrings): TRevAction;

    procedure MarkDirty(const VarName: string);
    function IsDirty(const VarName: string): Boolean;

    { Queue an event. Returns True if it should be sent now (none in flight). }
    function Queue(const Source, Name, Value: string; Merge: Boolean): Boolean;
    { Next event payload to send, or '' if nothing waits. Sets in-flight. }
    function NextEventXML: string;
    procedure EventDone;         // reply or timeout arrived
    function BuildEventXML(const Source, Name, Value: string): string;
    function CloseXML: string;

    property Doc: TRuiDoc read FDoc;
    property InFlight: Boolean read FInFlight;
    property OnFocused: TFocusQuery read FFocused write FFocused;
  end;

implementation

constructor TRuiSession.Create(const AProvider: string; ADoc: TRuiDoc);
begin
  Provider := AProvider;
  FDoc := ADoc;
  Node := ADoc.Node;
  FDirty := TStringList.Create;
  FDirty.Sorted := True;
  FDirty.Duplicates := dupIgnore;
  FQueue := TFPObjectList.Create(True);
  Notes := TStringList.Create;
end;

destructor TRuiSession.Destroy;
begin
  FDoc.Free;
  FDirty.Free;
  FQueue.Free;
  Notes.Free;
  inherited;
end;

function TRuiSession.CheckRev(NewRev: Integer): TRevAction;
begin
  if NewRev <= FDoc.Rev then Result := raIgnore           // duplicate or old
  else if NewRev = FDoc.Rev + 1 then Result := raApply
  else Result := raRefetch;                               // gap
end;

function TRuiSession.ApplyUI(NewDoc: TRuiDoc): TRevAction;
begin
  if NewDoc.Session <> FDoc.Session then Exit(raIgnore);
  Result := CheckRev(NewDoc.Rev);
  if Result <> raApply then Exit;
  FDoc.Free;
  FDoc := NewDoc;
  FDirty.Clear;
end;

function TRuiSession.ApplyPatch(P: TRuiPatch; Changed: TStrings): TRevAction;
var
  I, J: Integer;
  Op: TRuiOp;
  W: TRuiNode;
  F: TRuiField;
begin
  if P.Session <> FDoc.Session then Exit(raIgnore);
  Result := CheckRev(P.Rev);
  if Result <> raApply then Exit;
  Notes.Clear;
  for I := 0 to P.Ops.Count - 1 do
  begin
    Op := P.Op(I);
    case Op.Kind of
      okSetAttrs:
        begin
          W := FDoc.WidgetByKey(Op.Target);
          if W = nil then Continue;
          for J := 0 to Op.Attrs.Count - 1 do
            W.SetAttr(Op.Attrs.Names[J], Op.Attrs.ValueFromIndex[J]);
          Changed.Add(Op.Target);
        end;
      okSetValues:
        begin
          F := FDoc.FieldByVar(Op.Target);
          if F = nil then Continue;
          // SPEC 7.5: never overwrite a dirty field the user is editing
          if IsDirty(Op.Target) and Assigned(FFocused) and FFocused(Op.Target) then
            Continue;
          F.Values.Assign(Op.Values);
          J := FDirty.IndexOf(Op.Target);
          if J >= 0 then FDirty.Delete(J);
          Changed.Add(Op.Target);
        end;
      okOptions:
        begin
          F := FDoc.FieldByVar(Op.Target);
          if F = nil then Continue;
          F.OptLabels.Assign(Op.OptLabels);
          F.OptValues.Assign(Op.OptValues);
          Changed.Add(Op.Target);
        end;
      okNote:
        Notes.Add(Op.NoteType + '=' + Op.NoteText);
    end;
  end;
  FDoc.Rev := P.Rev;
end;

procedure TRuiSession.MarkDirty(const VarName: string);
begin
  FDirty.Add(VarName);
end;

function TRuiSession.IsDirty(const VarName: string): Boolean;
begin
  Result := FDirty.IndexOf(VarName) >= 0;
end;

function TRuiSession.Queue(const Source, Name, Value: string; Merge: Boolean): Boolean;
var
  I: Integer;
  E: TPendingEvent;
begin
  // SPEC 7.2: while one is in flight, merge repeated change events per widget
  if Merge then
    for I := 0 to FQueue.Count - 1 do
    begin
      E := TPendingEvent(FQueue[I]);
      if E.Merge and (E.Source = Source) then
      begin
        E.Value := Value;
        Exit(not FInFlight);
      end;
    end;
  E := TPendingEvent.Create;
  E.Source := Source;
  E.Name := Name;
  E.Value := Value;
  E.Merge := Merge;
  FQueue.Add(E);
  Result := not FInFlight;
end;

function TRuiSession.NextEventXML: string;
var
  E: TPendingEvent;
begin
  Result := '';
  if FInFlight or (FQueue.Count = 0) then Exit;
  E := TPendingEvent(FQueue[0]);
  Result := BuildEventXML(E.Source, E.Name, E.Value);
  FQueue.Delete(0);
  FInFlight := True;
  FDirty.Clear;                  // dirty until sent in an event
end;

procedure TRuiSession.EventDone;
begin
  FInFlight := False;
end;

function TRuiSession.BuildEventXML(const Source, Name, Value: string): string;
var
  I, J: Integer;
  F: TRuiField;
begin
  Result := '<event xmlns="' + RUI_NS + '" session="' + XmlEscape(FDoc.Session)
    + '" rev="' + IntToStr(FDoc.Rev) + '" source="' + XmlEscape(Source)
    + '" name="' + XmlEscape(Name) + '"';
  if Value <> '' then
    Result := Result + ' value="' + XmlEscape(Value) + '"';
  Result := Result + '><x xmlns="' + XDATA_NS + '" type="submit">';
  // every input field, hidden ones unchanged; fixed fields are not sent
  for I := 0 to FDoc.FieldCount - 1 do
  begin
    F := FDoc.Field(I);
    if F.FieldType = 'fixed' then Continue;
    Result := Result + '<field var="' + XmlEscape(F.VarName) + '">';
    for J := 0 to F.Values.Count - 1 do
      Result := Result + '<value>' + XmlEscape(F.Values[J]) + '</value>';
    Result := Result + '</field>';
  end;
  Result := Result + '</x></event>';
end;

function TRuiSession.CloseXML: string;
begin
  Result := '<close xmlns="' + RUI_NS + '" session="' + XmlEscape(FDoc.Session) + '"/>';
end;

end.
