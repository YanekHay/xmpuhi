program login_spike;
{
  Headless login check for vendor/uxmpp (PLAN §4, U1-U5).

  Logs in to the local Prosody as one account and prints every stanza
  that goes in or out, with timestamps. Exit code 0 = logged in, 1 = failed,
  2 = timed out. Run it after every uxmpp fix as a regression check.

  Usage:  login_spike [account] [timeout-seconds]     (default: alice 20)
  Reads   <repo>/.env  (XMPUHI_<ACCOUNT>_PASSWORD, XMPUHI_HOST)
}
{$mode delphi}{$H+}

uses
  cthreads, Interfaces, Classes, SysUtils, Forms, uxmpp;

type
  TSpike = class
    Finished: Boolean;
    LoggedIn: Boolean;
    procedure OnDebug(Sender: TObject; Value: string);
    procedure OnLogin(Sender: TObject);
    procedure OnLogout(Sender: TObject);
    procedure OnError(Sender: TObject; ErrMsg: string);
  end;

procedure Log(const S: string);
begin
  WriteLn(FormatDateTime('hh:nn:ss.zzz', Now), '  ', S);
  Flush(Output);
end;

procedure TSpike.OnDebug(Sender: TObject; Value: string);
var
  P: Integer;
begin
  // never print credentials: SASL PLAIN payload is just base64
  if Pos('<auth', Value) > 0 then
  begin
    P := Pos('<auth', Value);
    while (P <= Length(Value)) and (Value[P] <> '>') do Inc(P);
    Value := Copy(Value, 1, P) + '[redacted]</auth>';
  end;
  Log(Value);
end;

procedure TSpike.OnLogin(Sender: TObject);
begin
  Log('*** LOGGED IN');
  LoggedIn := True;
  Finished := True;
end;

procedure TSpike.OnLogout(Sender: TObject);
begin
  Log('*** LOGGED OUT / DISCONNECTED');
  Finished := True;
end;

procedure TSpike.OnError(Sender: TObject; ErrMsg: string);
begin
  Log('*** ERROR: ' + ErrMsg);
end;

function RepoEnv: TStringList;
var
  Path: string;
begin
  Result := TStringList.Create;
  Path := ExpandFileName(ExtractFilePath(ParamStr(0)) + '../../.env');
  if not FileExists(Path) then
    Path := GetEnvironmentVariable('HOME') + '/xmpuhi/.env';
  if FileExists(Path) then
    Result.LoadFromFile(Path)
  else
    raise Exception.Create('.env not found - run scripts/setup-wsl.sh first');
end;

var
  Env: TStringList;
  Spike: TSpike;
  X: TXmpp;
  Account, Host: string;
  TimeoutSec: Integer;
  Deadline: TDateTime;
begin
  Account := 'alice';
  TimeoutSec := 20;
  if ParamCount >= 1 then Account := ParamStr(1);
  if ParamCount >= 2 then TimeoutSec := StrToIntDef(ParamStr(2), 20);

  Application.Initialize;
  Env := RepoEnv;
  Host := Env.Values['XMPUHI_HOST'];
  if Host = '' then Host := 'localhost';

  Spike := TSpike.Create;
  // uxmpp creates an LCL TTimer: this fails ("No timers available") when built
  // with the nogui widgetset, and the exception would otherwise be swallowed.
  try
    X := TXmpp.Create;
  except
    on E: Exception do
    begin
      Log('*** TXmpp.Create raised ' + E.ClassName + ': ' + E.Message);
      Halt(3);
    end;
  end;
  try
    X.Host := Host;
    X.Port := '5222';
    X.JabberID := Account + '@' + Host;
    X.Password := Env.Values['XMPUHI_' + UpperCase(Account) + '_PASSWORD'];
    X.Resource := 'spike';
    X.OnDebugXML := Spike.OnDebug;
    X.OnLogin := Spike.OnLogin;
    X.OnLogout := Spike.OnLogout;
    X.OnError := Spike.OnError;

    Log(Format('connecting %s to %s:5222 (timeout %ds)', [X.JabberID, Host, TimeoutSec]));
    X.Login;

    Deadline := Now + TimeoutSec / SecsPerDay;
    while (not Spike.Finished) and (Now < Deadline) do
    begin
      CheckSynchronize(20);          // deliver TTCPThread.Synchronize calls
      Application.ProcessMessages;   // TTimer etc.
    end;

    if Spike.LoggedIn then
    begin
      Log('RESULT: PASS');
      ExitCode := 0;
    end
    else if Spike.Finished then
    begin
      Log('RESULT: FAIL');
      ExitCode := 1;
    end
    else
    begin
      Log(Format('RESULT: TIMEOUT after %ds (no login, no disconnect)', [TimeoutSec]));
      ExitCode := 2;
    end;
  finally
    // Logout/Destroy can block on a stuck socket thread; skip clean-up on timeout
    if ExitCode <> 2 then
    begin
      X.Free;
      Spike.Free;
    end;
    Env.Free;
  end;
  if ExitCode = 2 then
    Halt(2);
end.
