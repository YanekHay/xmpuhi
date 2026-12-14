{ Image checks before decoding (SPEC 9.1): PNG, JPEG, GIF only; <= 256 KiB;
  <= 4096 x 4096 px, read from the header. No LCL. }
unit ruiimage;

{$mode objfpc}{$H+}

interface

uses
  SysUtils;

const
  MAX_IMAGE_BYTES = 256 * 1024;
  MAX_IMAGE_SIDE = 4096;

type
  TImageKind = (ikNone, ikPNG, ikJPEG, ikGIF);

{ Returns the kind, or ikNone with Reason set. }
function CheckImage(const Data: RawByteString; out W, H: Integer; out Reason: string): TImageKind;

implementation

function B(const S: RawByteString; I: Integer): Integer; inline;
begin
  Result := Ord(S[I + 1]);           // 0-based
end;

function HeaderSize(const S: RawByteString; out Kind: TImageKind; out W, H: Integer): Boolean;
var
  I, Len, M: Integer;
begin
  Result := False;
  Kind := ikNone;
  W := 0;
  H := 0;
  Len := Length(S);
  if (Len >= 24) and (Copy(S, 1, 8) = #$89'PNG'#13#10#$1A#10) and (Copy(S, 13, 4) = 'IHDR') then
  begin
    Kind := ikPNG;
    W := (B(S, 16) shl 24) or (B(S, 17) shl 16) or (B(S, 18) shl 8) or B(S, 19);
    H := (B(S, 20) shl 24) or (B(S, 21) shl 16) or (B(S, 22) shl 8) or B(S, 23);
    Exit(True);
  end;
  if (Len >= 10) and ((Copy(S, 1, 6) = 'GIF87a') or (Copy(S, 1, 6) = 'GIF89a')) then
  begin
    Kind := ikGIF;
    W := B(S, 6) or (B(S, 7) shl 8);
    H := B(S, 8) or (B(S, 9) shl 8);
    Exit(True);
  end;
  if (Len >= 4) and (B(S, 0) = $FF) and (B(S, 1) = $D8) then
  begin
    I := 2;
    while I + 9 < Len do
    begin
      if B(S, I) <> $FF then Exit(False);
      M := B(S, I + 1);
      if (M >= $C0) and (M <= $CF) and not (M in [$C4, $C8, $CC]) then
      begin
        Kind := ikJPEG;
        H := (B(S, I + 5) shl 8) or B(S, I + 6);
        W := (B(S, I + 7) shl 8) or B(S, I + 8);
        Exit(True);
      end;
      I := I + 2 + ((B(S, I + 2) shl 8) or B(S, I + 3));
    end;
  end;
end;

function CheckImage(const Data: RawByteString; out W, H: Integer; out Reason: string): TImageKind;
begin
  Reason := '';
  if Length(Data) > MAX_IMAGE_BYTES then
  begin
    Reason := 'image larger than 256 KiB';
    W := 0; H := 0;
    Exit(ikNone);
  end;
  if not HeaderSize(Data, Result, W, H) then
  begin
    Reason := 'not a PNG, JPEG or GIF image';
    Exit(ikNone);
  end;
  if (W < 1) or (H < 1) or (W > MAX_IMAGE_SIDE) or (H > MAX_IMAGE_SIDE) then
  begin
    Reason := Format('image is %d x %d px (limit 4096 x 4096)', [W, H]);
    Result := ikNone;
  end;
end;

end.
