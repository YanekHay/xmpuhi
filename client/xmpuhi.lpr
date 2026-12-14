{ xmpuhi - XMPP desktop client that renders remote UIs sent by contacts.
  Build (WSL):  lazbuild --ws=gtk2 client/xmpuhi.lpi }
program xmpuhi;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Interfaces, Forms, mainform;

begin
  RequireDerivedFormResource := False;
  Application.Initialize;
  Application.CreateForm(TMainForm, Main);
  Application.Run;
end.
