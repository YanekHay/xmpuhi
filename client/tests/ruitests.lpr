{ Headless unit tests for client/rui (parser limits, revision rules, dirty
  fields, event XML). Ids refer to SPEC 11 where a test covers one.
  Build + run:  cd client/tests && fpc -Fu../rui -FUlib ruitests.lpr && ./ruitests -a }
program ruitests;

{$mode objfpc}{$H+}

uses
  Classes, SysUtils, fpcunit, testregistry, consoletestrunner,
  ruimodel, ruiparser, ruisession, ruiimage;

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

var
  App: TTestRunner;
begin
  RegisterTest(TParserTests);
  RegisterTest(TSessionTests);
  RegisterTest(TImageTests);
  DefaultFormat := fPlain;
  DefaultRunAllTests := True;
  App := TTestRunner.Create(nil);
  App.Initialize;
  App.Run;
  App.Free;
end.
