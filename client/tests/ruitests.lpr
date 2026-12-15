{ Headless unit tests for client/rui (parser limits, revision rules, dirty
  fields, event XML). Ids refer to SPEC 11 where a test covers one.
  Build + run:  cd client/tests && fpc -Fu../rui -FUlib ruitests.lpr && ./ruitests -a }
program ruitests;

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpcunit, testregistry, consoletestrunner,
  ruimodel, ruiparser, ruisession, ruiimage, ruidesign;

const
  NSA = ' xmlns="urn:xmpuhi:remote-ui:0"';

function Fields: string;
begin
  Result := '<x xmlns="jabber:x:data" type="form"><title>T</title>'
    + '<field var="target" type="text-single" label="Target">'
    + '<validate xmlns="http://jabber.org/protocol/xdata-validate" datatype="xs:integer">'
    + '<range min="5" max="30"/></validate><value>21</value></field>'
    + '<field var="note" type="text-single" label="Note"><value></value></field>'
    + '<field var="eco" type="boolean" label="Eco"><value>0</value></field>'
    + '<field var="room" type="list-single" label="Room"><value>k</value>'
    + '<option label="Kitchen"><value>k</value></option></field>'
    + '<field var="device" type="hidden"><value>th-01</value></field>'
    + '<field var="model" type="fixed"><value>XT</value></field>'
    + '</x>';
end;

function UI(const Body: string; const Head: string = ''): string;
begin
  Result := '<ui' + NSA + ' node="t" session="48ff3e00a1b2c3d4" rev="1" struct="1"' + Head + '>'
    + Fields + '<layout><window title="T">' + Body + '</window></layout></ui>';
end;

function GoodBody: string;
begin
  Result := '<vbox><label id="temp" text="21 C" style="heading"/>'
    + '<hbox orient="auto"><button id="up" text="+" event="temp_up"/></hbox>'
    + '<slider var="target" step="1" event="target" trigger="release"/>'
    + '<edit var="note" maxlength="200"/><checkbox var="eco" event="eco"/>'
    + '<dropdown var="room" event="room"/>'
    + '<image id="cam" src="cid:sha1+abc@bob.xmpp.org" alt="x"/></vbox>';
end;

type
  TParserTests = class(TTestCase)
  private
    procedure ExpectReject(const XML, Why: string);
  published
    procedure GoodUI;
    procedure C01_TooLarge;
    procedure C02_TooDeep;
    procedure C03_TooManyWidgets;
    procedure C04_UnknownElement;
    procedure C05_OptionalNotAdvertised;
    procedure C06_TypeMismatch;
    procedure C07_DuplicateId;
    procedure C08_BadScheme;
    procedure VarWithoutField;
    procedure HiddenPlaced;
    procedure BadEnumValue;
    procedure LongLabel;
    procedure DoctypeRejected;
    procedure ButtonNeedsId;
    procedure PatchUnknownId;
    procedure PatchForbiddenAttr;
    procedure C16_TextKeptLiteral;
  end;

  TSessionTests = class(TTestCase)
  private
    FFocus: string;
    function Focused(const Key: string): Boolean;
    function NewSession: TRuiSession;
    function Patch(Rev: Integer; const Ops: string): TRuiPatch;
  published
    procedure C11_OldRevIgnored;
    procedure C12_GapRefetch;
    procedure PatchApplied;
    procedure C18_DirtyFocusedKept;
    procedure DirtyNotFocusedUpdated;
    procedure EventCarriesAllFields;
    procedure EventsOneInFlightAndMerged;
  end;

  { The designer's canvas (SPEC 6.2 #canvas) and the design model. }
  TDesignTests = class(TTestCase)
  private
    function Sample: TDesign;
    procedure ExpectReject(const XML, Why: string; Features: TRuiFeatures);
  published
    procedure CanvasNeedsFeature;
    procedure RoundTrip;
    procedure GeometryOutsideCanvas;
    procedure CanvasChildNeedsXY;
    procedure CanvasBounds;
    procedure MoveIsPatch;
    procedure AddIsStructure;
    procedure PatchGeometryOffCanvas;
    procedure ValueChecks;
    procedure InputsReportEveryChange;
    procedure TextareaKeepsEmptyLines;
    procedure StaleValuesDropped;
    procedure SyncInPlace;
    procedure SyncNeedsSameStructure;
  end;

  TImageTests = class(TTestCase)
  published
    procedure PngOk;
    procedure C13_HugeHeader;
    procedure C14_NotAnImage;
  end;

{ TParserTests }

procedure TParserTests.ExpectReject(const XML, Why: string);
var
  D: TRuiDoc;
begin
  try
    D := ParseUI(XML);
    D.Free;
    Fail('accepted, expected rejection: ' + Why);
  except
    on E: ERuiReject do
      AssertTrue('reason "' + E.Message + '" should mention "' + Why + '"',
        Pos(Why, E.Message) > 0);
  end;
end;

procedure TParserTests.GoodUI;
var
  D: TRuiDoc;
begin
  D := ParseUI(UI(GoodBody));
  try
    AssertEquals('session', '48ff3e00a1b2c3d4', D.Session);
    AssertEquals('fields', 6, D.FieldCount);
    AssertEquals('root', 'window', D.Root.Tag);
    AssertEquals('slider bound', 'target', D.WidgetByKey('target').Attr('var'));
    AssertEquals('value', '21', D.FieldByVar('target').Value);
    AssertEquals('range', '30', D.FieldByVar('target').RangeMax);
    AssertEquals('option', 'Kitchen', D.FieldByVar('room').OptLabels[0]);
  finally
    D.Free;
  end;
end;

procedure TParserTests.C01_TooLarge;
begin
  ExpectReject(UI('<label id="a" text="' + StringOfChar('x', 1000) + '"/>'
    + StringOfChar(' ', 70000)), '64 KiB');
end;

procedure TParserTests.C02_TooDeep;
var
  S: string;
  I: Integer;
begin
  S := '';
  for I := 1 to 16 do S := S + '<vbox>';
  S := S + '<label id="deep" text="x"/>';
  for I := 1 to 16 do S := S + '</vbox>';
  ExpectReject(UI(S), 'deeper than 16');
end;

procedure TParserTests.C03_TooManyWidgets;
var
  S: string;
  I: Integer;
begin
  S := '<vbox>';
  for I := 1 to 500 do S := S + '<separator/>';
  ExpectReject(UI(S + '</vbox>'), 'more than 500 widgets');
end;

procedure TParserTests.C04_UnknownElement;
begin
  ExpectReject(UI('<vbox><script id="s"/></vbox>'), 'unknown element <script>');
end;

procedure TParserTests.C05_OptionalNotAdvertised;
begin
  ExpectReject(UI('<vbox><chart id="c" kind="line"/></vbox>'), 'was not advertised');
end;

procedure TParserTests.C06_TypeMismatch;
begin
  ExpectReject(UI('<vbox><checkbox var="note"/></vbox>'), 'cannot show a text-single');
end;

procedure TParserTests.C07_DuplicateId;
begin
  ExpectReject(UI('<vbox><label id="a" text="1"/><label id="a" text="2"/></vbox>'), 'duplicate id/var');
end;

procedure TParserTests.C08_BadScheme;
begin
  ExpectReject(UI('<vbox><image id="i" src="file:///etc/passwd"/></vbox>'), 'URI scheme not allowed');
  ExpectReject(UI('<vbox><link id="l" text="x" href="javascript:alert(1)"/></vbox>'), 'URI scheme not allowed');
  ExpectReject(UI('<vbox><image id="i" src="https://evil.example/x.png"/></vbox>'), 'URI scheme not allowed');
end;

procedure TParserTests.VarWithoutField;
begin
  ExpectReject(UI('<vbox><edit var="nope"/></vbox>'), 'has no field');
end;

procedure TParserTests.HiddenPlaced;
begin
  ExpectReject(UI('<vbox><edit var="device"/></vbox>'), 'cannot show a hidden field');
end;

procedure TParserTests.BadEnumValue;
begin
  ExpectReject(UI('<vbox><label id="a" text="x" style="blink"/></vbox>'), 'bad value "blink"');
end;

procedure TParserTests.LongLabel;
begin
  ExpectReject(UI('<vbox><label id="a" text="' + StringOfChar('y', 1025) + '"/></vbox>'), '1024 characters');
end;

procedure TParserTests.DoctypeRejected;
begin
  ExpectReject('<!DOCTYPE ui [<!ENTITY a "aaaa">]>' + UI('<vbox/>'), 'DTD');
end;

procedure TParserTests.ButtonNeedsId;
begin
  ExpectReject(UI('<vbox><button text="x" event="go"/></vbox>'), 'needs an id');
end;

procedure TParserTests.PatchUnknownId;
var
  D: TRuiDoc;
  P: TRuiPatch;
begin
  D := ParseUI(UI(GoodBody));
  try
    try
      P := ParsePatch('<patch' + NSA + ' session="48ff3e00a1b2c3d4" rev="2"><set id="ghost" text="x"/></patch>', D);
      P.Free;
      Fail('patch for unknown id accepted');
    except
      on E: ERuiReject do ;
    end;
  finally
    D.Free;
  end;
end;

procedure TParserTests.PatchForbiddenAttr;
var
  D: TRuiDoc;
  P: TRuiPatch;
begin
  D := ParseUI(UI(GoodBody));
  try
    try
      P := ParsePatch('<patch' + NSA + ' session="48ff3e00a1b2c3d4" rev="2"><set id="up" event="format"/></patch>', D);
      P.Free;
      Fail('patch changing event accepted');
    except
      on E: ERuiReject do ;
    end;
  finally
    D.Free;
  end;
end;

procedure TParserTests.C16_TextKeptLiteral;
var
  D: TRuiDoc;
begin
  D := ParseUI(UI('<vbox><label id="a" text="&lt;b&gt;bold&lt;/b&gt; &amp;&amp; Save"/></vbox>'));
  try
    AssertEquals('<b>bold</b> && Save', D.WidgetByKey('a').Attr('text'));
  finally
    D.Free;
  end;
end;

{ TSessionTests }

function TSessionTests.Focused(const Key: string): Boolean;
begin
  Result := Key = FFocus;
end;

function TSessionTests.NewSession: TRuiSession;
begin
  Result := TRuiSession.Create('thermo@localhost/bot', ParseUI(UI(GoodBody)));
  Result.OnFocused := @Focused;
end;

function TSessionTests.Patch(Rev: Integer; const Ops: string): TRuiPatch;
begin
  Result := ParsePatch('<patch' + NSA + ' session="48ff3e00a1b2c3d4" rev="' + IntToStr(Rev)
    + '">' + Ops + '</patch>', nil);
end;

procedure TSessionTests.C11_OldRevIgnored;
var
  S: TRuiSession;
  P: TRuiPatch;
  C: TStringList;
begin
  S := NewSession;
  P := Patch(1, '<set id="temp" text="old"/>');
  C := TStringList.Create;
  try
    AssertTrue(S.ApplyPatch(P, C) = raIgnore);
    AssertEquals('21 C', S.Doc.WidgetByKey('temp').Attr('text'));
  finally
    C.Free; P.Free; S.Free;
  end;
end;

procedure TSessionTests.C12_GapRefetch;
var
  S: TRuiSession;
  P: TRuiPatch;
  C: TStringList;
begin
  S := NewSession;
  P := Patch(3, '<set id="temp" text="x"/>');
  C := TStringList.Create;
  try
    AssertTrue(S.ApplyPatch(P, C) = raRefetch);
  finally
    C.Free; P.Free; S.Free;
  end;
end;

procedure TSessionTests.PatchApplied;
var
  S: TRuiSession;
  P: TRuiPatch;
  C: TStringList;
begin
  S := NewSession;
  P := Patch(2, '<set id="temp" text="22 C"/><set var="target"><value>22</value></set>'
    + '<options var="room"><option label="Garage"><value>g</value></option></options>'
    + '<note type="info">Saved</note>');
  C := TStringList.Create;
  try
    AssertTrue(S.ApplyPatch(P, C) = raApply);
    AssertEquals('22 C', S.Doc.WidgetByKey('temp').Attr('text'));
    AssertEquals('22', S.Doc.FieldByVar('target').Value);
    AssertEquals('Garage', S.Doc.FieldByVar('room').OptLabels[0]);
    AssertEquals(2, S.Doc.Rev);
    AssertEquals('info=Saved', S.Notes[0]);
  finally
    C.Free; P.Free; S.Free;
  end;
end;

procedure TSessionTests.C18_DirtyFocusedKept;
var
  S: TRuiSession;
  P: TRuiPatch;
  C: TStringList;
begin
  S := NewSession;
  S.Doc.FieldByVar('note').SetValue('user typing');
  S.MarkDirty('note');
  FFocus := 'note';
  P := Patch(2, '<set var="note"><value>from provider</value></set>');
  C := TStringList.Create;
  try
    AssertTrue(S.ApplyPatch(P, C) = raApply);
    AssertEquals('user typing', S.Doc.FieldByVar('note').Value);
  finally
    FFocus := '';
    C.Free; P.Free; S.Free;
  end;
end;

procedure TSessionTests.DirtyNotFocusedUpdated;
var
  S: TRuiSession;
  P: TRuiPatch;
  C: TStringList;
begin
  S := NewSession;
  S.Doc.FieldByVar('note').SetValue('user typing');
  S.MarkDirty('note');
  P := Patch(2, '<set var="note"><value>from provider</value></set>');
  C := TStringList.Create;
  try
    S.ApplyPatch(P, C);
    AssertEquals('from provider', S.Doc.FieldByVar('note').Value);
  finally
    C.Free; P.Free; S.Free;
  end;
end;

procedure TSessionTests.EventCarriesAllFields;
var
  S: TRuiSession;
  X: string;
begin
  S := NewSession;
  try
    S.Doc.FieldByVar('note').SetValue('hello <from> Pascal & uxmpp');
    X := S.BuildEventXML('up', 'temp_up', '');
    AssertTrue('escaped', Pos('hello &lt;from&gt; Pascal &amp; uxmpp', X) > 0);
    AssertTrue('hidden sent', Pos('<field var="device"><value>th-01</value>', X) > 0);
    AssertTrue('fixed not sent', Pos('"model"', X) = 0);
    AssertTrue('rev', Pos('rev="1"', X) > 0);
  finally
    S.Free;
  end;
end;

procedure TSessionTests.EventsOneInFlightAndMerged;
var
  S: TRuiSession;
  X: string;
begin
  S := NewSession;
  try
    AssertTrue(S.Queue('target', 'target', '', True));
    X := S.NextEventXML;
    AssertTrue(X <> '');
    AssertFalse('second waits', S.Queue('target', 'target', '', True));
    AssertFalse(S.Queue('target', 'target', '', True));
    AssertEquals('nothing while in flight', '', S.NextEventXML);
    S.EventDone;
    AssertTrue(S.NextEventXML <> '');
    S.EventDone;
    AssertEquals('merged into one', '', S.NextEventXML);
  finally
    S.Free;
  end;
end;

{ TImageTests }

function Png(W, H: Cardinal): RawByteString;
begin
  Result := #$89'PNG'#13#10#$1A#10#0#0#0#13'IHDR'
    + Chr(W shr 24) + Chr((W shr 16) and 255) + Chr((W shr 8) and 255) + Chr(W and 255)
    + Chr(H shr 24) + Chr((H shr 16) and 255) + Chr((H shr 8) and 255) + Chr(H and 255)
    + #8#2#0#0#0;
end;

procedure TImageTests.PngOk;
var
  W, H: Integer;
  R: string;
begin
  AssertTrue(CheckImage(Png(160, 24), W, H, R) = ikPNG);
  AssertEquals(160, W);
end;

procedure TImageTests.C13_HugeHeader;
var
  W, H: Integer;
  R: string;
begin
  AssertTrue(CheckImage(Png(50000, 50000), W, H, R) = ikNone);
  AssertTrue(Pos('50000', R) > 0);
end;

procedure TImageTests.C14_NotAnImage;
var
  W, H: Integer;
  R: string;
begin
  AssertTrue(CheckImage('<svg onload="x"/>', W, H, R) = ikNone);
end;

{ TDesignTests }

function TDesignTests.Sample: TDesign;
var
  I: Integer;
begin
  Result := TDesign.Create;
  Result.Title := 'Panel & <co>';
  for I := Low(DESIGN_KINDS) to High(DESIGN_KINDS) do
    Result.Add(DESIGN_KINDS[I], 10 + I * 5, 20 + I * 30);
end;

procedure TDesignTests.ExpectReject(const XML, Why: string; Features: TRuiFeatures);
var
  D: TRuiDoc;
begin
  try
    D := ParseUI(XML, Features);
    D.Free;
    Fail('accepted, expected rejection: ' + Why);
  except
    on E: ERuiReject do
      AssertTrue('reason "' + E.Message + '" should mention "' + Why + '"',
        Pos(Why, E.Message) > 0);
  end;
end;

procedure TDesignTests.CanvasNeedsFeature;
var
  D: TDesign;
begin
  D := Sample;
  try
    ExpectReject(D.ToXML('design', 'abcdef0123456789', 1, 1, nil),
      'optional widget <canvas> was not advertised', []);
  finally
    D.Free;
  end;
end;

procedure TDesignTests.RoundTrip;
var
  D, D2: TDesign;
  Doc: TRuiDoc;
  X: string;
begin
  D := Sample;
  try
    D.Find('dropdown1').Value := 'Two';
    D.Find('textarea1').Value := 'line 1'#10'line 2';
    X := D.ToXML('design', 'abcdef0123456789', 1, 1, nil);
    Doc := ParseUI(X, [rfCanvas]);
    try
      AssertEquals(8, Doc.Root.Child(0).ChildCount);
      AssertEquals('Panel & <co>', Doc.Root.Attr('title'));
      D2 := DesignFromDoc(Doc);
      try
        AssertEquals(X, D2.ToXML('design', 'abcdef0123456789', 1, 1, nil));
      finally
        D2.Free;
      end;
    finally
      Doc.Free;
    end;
  finally
    D.Free;
  end;
end;

procedure TDesignTests.GeometryOutsideCanvas;
begin
  ExpectReject(UI('<vbox><label id="a" text="x" x="1" y="2"/></vbox>'),
    'outside a <canvas>', [rfCanvas]);
end;

procedure TDesignTests.CanvasChildNeedsXY;
begin
  ExpectReject(UI('<canvas width="100" height="100"><label id="a" text="x"/></canvas>'),
    'needs x and y', [rfCanvas]);
  ExpectReject(UI('<canvas><label id="a" text="x" x="1" y="1"/></canvas>'),
    'needs width and height', [rfCanvas]);
end;

procedure TDesignTests.CanvasBounds;
begin
  ExpectReject(UI('<canvas width="100" height="100"><label id="a" text="x" x="5000" y="1"/></canvas>'),
    'bad value "5000"', [rfCanvas]);
  ExpectReject(UI('<canvas width="100" height="100"><label id="a" text="x" x="1" y="1" w="0"/></canvas>'),
    'bad value "0"', [rfCanvas]);
  ExpectReject(UI('<canvas width="9999" height="100"><label id="a" text="x" x="1" y="1"/></canvas>'),
    'bad value "9999"', [rfCanvas]);
end;

procedure TDesignTests.MoveIsPatch;
var
  Old, New: TDesign;
  Doc: TRuiDoc;
  S: TRuiSession;
  P: TRuiPatch;
  Ops: string;
  Changed: TStringList;
begin
  Old := Sample;
  New := TDesign.Create;
  Changed := TStringList.Create;
  try
    New.Assign(Old);
    New.Find('button1').X := 200;
    New.Find('button1').W := 150;
    New.Find('slider1').Value := '70';
    New.Find('checkbox1').Text := 'Lights on';
    New.Width := 600;
    AssertTrue('same structure', DesignDiff(Old, New, Ops));
    AssertTrue(Pos('<set id="button1" x="200" w="150"/>', Ops) > 0);
    AssertTrue(Pos('<set var="slider1"><value>70</value></set>', Ops) > 0);
    Doc := ParseUI(Old.ToXML('design', 'abcdef0123456789', 1, 1, nil), [rfCanvas]);
    S := TRuiSession.Create('alice@localhost/x', Doc);
    try
      P := ParsePatch('<patch' + NSA + ' session="abcdef0123456789" rev="2">' + Ops + '</patch>', S.Doc);
      try
        AssertTrue(S.ApplyPatch(P, Changed) = raApply);
      finally
        P.Free;
      end;
      AssertEquals('200', S.Doc.WidgetByKey('button1').Attr('x'));
      AssertEquals('Lights on', S.Doc.WidgetByKey('checkbox1').Attr('text'));
      AssertEquals('600', S.Doc.WidgetByKey('canvas').Attr('width'));
      AssertEquals('70', S.Doc.FieldByVar('slider1').Value);
    finally
      S.Free;
    end;
  finally
    Changed.Free;
    Old.Free;
    New.Free;
  end;
end;

procedure TDesignTests.AddIsStructure;
var
  Old, New: TDesign;
  Ops: string;
begin
  Old := Sample;
  New := TDesign.Create;
  try
    New.Assign(Old);
    New.Add('button', 5, 5);
    AssertFalse('added widget', DesignDiff(Old, New, Ops));
    New.Assign(Old);
    New.Find('dropdown1').Options := 'A,B';
    AssertFalse('new options', DesignDiff(Old, New, Ops));
    New.Assign(Old);
    AssertTrue(DesignDiff(Old, New, Ops));
    AssertEquals('no change, no ops', '', Ops);
  finally
    Old.Free;
    New.Free;
  end;
end;

procedure TDesignTests.PatchGeometryOffCanvas;
var
  Doc: TRuiDoc;
begin
  Doc := ParseUI(UI(GoodBody));
  try
    try
      ParsePatch('<patch' + NSA + ' session="48ff3e00a1b2c3d4" rev="2"><set id="temp" x="3"/></patch>', Doc).Free;
      Fail('accepted x outside a canvas');
    except
      on E: ERuiReject do AssertTrue(Pos('outside a <canvas>', E.Message) > 0);
    end;
    try
      ParsePatch('<patch' + NSA + ' session="48ff3e00a1b2c3d4" rev="2"><set id="cam" width="3"/></patch>', Doc).Free;
      Fail('accepted width on an image');
    except
      on E: ERuiReject do AssertTrue(Pos('may not set width', E.Message) > 0);
    end;
  finally
    Doc.Free;
  end;
end;

procedure TDesignTests.ValueChecks;
var
  D: TDesign;
  L: TStringList;
  V, R: string;

  function Check(const Pairs: array of string): string;
  var
    I: Integer;
  begin
    L.Clear;
    for I := 0 to High(Pairs) div 2 do
      L.Add(Pairs[I * 2] + #1 + Pairs[I * 2 + 1]);
    if DesignCheckValues(D, L, V, R) then Result := 'ok' else Result := V + ':' + R;
  end;

begin
  D := Sample;
  L := TStringList.Create;
  L.NameValueSeparator := #1;
  try
    AssertEquals('ok', Check(['slider1', '100', 'dropdown1', 'Three', 'checkbox1', '1', 'edit1', 'hi']));
    AssertEquals('slider1:out-of-range', Check(['slider1', '101']));
    AssertEquals('slider1:datatype', Check(['slider1', '5.5']));
    AssertEquals('dropdown1:not-an-option', Check(['dropdown1', 'Four']));
    AssertEquals('checkbox1:not-boolean', Check(['checkbox1', 'yes']));
    AssertEquals('button1:unknown-field', Check(['button1', 'x']));
    AssertEquals('nope:unknown-field', Check(['nope', 'x']));
    AssertEquals('edit1:duplicate', Check(['edit1', 'a', 'edit1', 'b']));
    AssertEquals('edit1:too-long', Check(['edit1', StringOfChar('a', EDIT_MAXLEN + 1)]));
  finally
    L.Free;
    D.Free;
  end;
end;

procedure TDesignTests.InputsReportEveryChange;
const
  INPUT_IDS: array[0..4] of string = ('edit1', 'textarea1', 'slider1', 'checkbox1', 'dropdown1');
var
  I: Integer;
  D: TDesign;
  Doc: TRuiDoc;
  K: string;
begin
  D := Sample;
  Doc := ParseUI(D.ToXML('design', 'abcdef0123456789', 1, 1, nil), [rfCanvas]);
  try
    for I := 0 to High(INPUT_IDS) do
    begin
      K := INPUT_IDS[I];
      AssertTrue(K + ' present', Doc.WidgetByKey(K) <> nil);
      AssertEquals(K, 'change', Doc.WidgetByKey(K).Attr('event'));
      if I <= 2 then AssertEquals(K, 'change', Doc.WidgetByKey(K).Attr('trigger'));
    end;
  finally
    Doc.Free;
    D.Free;
  end;
end;

procedure TDesignTests.TextareaKeepsEmptyLines;
var
  D: TDesign;
begin
  D := Sample;
  try
    AssertEquals('<value>a</value><value></value><value>b</value><value></value>',
      ValueXML(D.Find('textarea1'), 'a'#10#10'b'#10));
    AssertEquals('<value></value>', ValueXML(D.Find('textarea1'), ''));
    AssertEquals('<value>a &lt;b&gt;</value>', ValueXML(D.Find('edit1'), 'a <b>'));
  finally
    D.Free;
  end;
end;

procedure TDesignTests.StaleValuesDropped;
var
  D: TDesign;
  L: TStringList;
begin
  D := Sample;
  L := TStringList.Create;
  L.NameValueSeparator := #1;
  try
    PutValue(L, 'slider1', '90');
    PutValue(L, 'dropdown1', 'Two');
    PutValue(L, 'edit1', 'x');
    PutValue(L, 'edit1', '');             // cleared by the viewer: kept as empty
    PutValue(L, 'gone', '1');
    D.Find('slider1').MaxV := 50;
    D.Find('dropdown1').Options := 'A,B';
    CleanValues(D, L);
    AssertEquals(1, L.Count);
    AssertEquals('', OverlayValue(L, 'edit1', 'default'));
  finally
    L.Free;
    D.Free;
  end;
end;

procedure TDesignTests.SyncInPlace;
var
  D: TDesign;
  Cur, New: TRuiDoc;
  Vals, Keys: TStringList;
begin
  D := Sample;
  Vals := TStringList.Create;
  Vals.NameValueSeparator := #1;
  Keys := TStringList.Create;
  Cur := ParseUI(D.ToXML('design', 'abcdef0123456789', 1, 1, nil), [rfCanvas]);
  PutValue(Vals, 'checkbox1', '1');
  D.Find('button1').X := 222;
  D.Find('label1').Visible := False;
  New := ParseUI(D.ToXML('design', 'abcdef0123456789', 4, 1, Vals), [rfCanvas]);
  try
    AssertTrue(SyncDoc(Cur, New, Keys));
    Keys.Sort;
    AssertEquals('button1,checkbox1,label1', Keys.CommaText);
    AssertEquals('1', Cur.FieldByVar('checkbox1').Value);
    AssertEquals('222', Cur.WidgetByKey('button1').Attr('x'));
    AssertEquals('false', Cur.WidgetByKey('label1').Attr('visible'));
    AssertEquals(4, Cur.Rev);
    Keys.Clear;
    AssertTrue(SyncDoc(Cur, New, Keys));
    AssertEquals('nothing new', 0, Keys.Count);
  finally
    New.Free;
    Cur.Free;
    Keys.Free;
    Vals.Free;
    D.Free;
  end;
end;

procedure TDesignTests.SyncNeedsSameStructure;
var
  D: TDesign;
  Cur, New: TRuiDoc;
  Keys: TStringList;
begin
  D := Sample;
  Keys := TStringList.Create;
  Cur := ParseUI(D.ToXML('design', 'abcdef0123456789', 1, 1, nil), [rfCanvas]);
  D.Add('button', 5, 5);
  New := ParseUI(D.ToXML('design', 'abcdef0123456789', 2, 2, nil), [rfCanvas]);
  try
    AssertFalse(SyncDoc(Cur, New, Keys));
  finally
    New.Free;
    Cur.Free;
    Keys.Free;
    D.Free;
  end;
end;

var
  App: TTestRunner;
begin
  RegisterTest(TParserTests);
  RegisterTest(TSessionTests);
  RegisterTest(TImageTests);
  RegisterTest(TDesignTests);
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Run;
  App.Free;
end.
