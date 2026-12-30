; build/openshelf-blood.iss — Inno Setup script for the OpenShelf Blood installer.
;
; Build:  ISCC.exe build\openshelf-blood.iss
; Needs the portable folder from build\build-blood-win.js (dist\OpenShelf-Blood-portable).
; Installs per-user only (no admin prompt) into %LOCALAPPDATA%\Programs\OpenShelf Blood,
; with its own AppId, mutex, shortcuts and uninstall entry so it coexists with the
; JavaScript OpenShelf installer.
;
; If the JavaScript OpenShelf is installed, a wizard page offers:
;   - install separately (default; also what silent installs do), or
;   - replace: copy the JS library folders, sort settings and thumbnail settings
;     into the Blood data dir FIRST, verify the copy, and only then run the JS
;     uninstaller. If the copy fails the JS version is left installed.

#define AppName "OpenShelf Blood"
#define AppVersion "1.2.3"
#define AppPublisher "Marusame00"
#define AppUrl "https://github.com/Marusame00/OpenShelf"
#define AppExe "OpenShelf Blood.exe"
#define ServerExe "openshelf-blood.exe"
; The launcher holds this mutex (OpenShelf.Blood.Launcher.SingleInstance).
; It is not used as [Setup] AppMutex because Inno checks AppMutex before any
; script hook, which aborted silent upgrades over a running copy; instead
; PrepareToInstall below stops the running launcher/server from {app}.

#ifndef AppIdGuid
  #define AppIdGuid "A3D9F1C7-6E2B-4B8A-9F5D-2C7E1A4B6D83"
#endif
#ifndef DataDirName
  #define DataDirName "OpenShelf-Blood"
#endif
#ifndef OutputBase
  #define OutputBase "OpenShelf-Blood-" + AppVersion + "-setup-win-x64"
#endif
; The JavaScript OpenShelf installer's AppId (its uninstall key is {AppId}_is1)
; and its default install folder. Both are overridable so the replace path can
; be tested against a fake install without touching the real one.
#ifndef JsAppId
  #define JsAppId "{8F3C1B42-5D7A-4E19-9C2B-6A1F0D3E7B54}"
#endif
#ifndef JsFallbackDir
  #define JsFallbackDir "{localappdata}\Programs\OpenShelf"
#endif

[Setup]
AppId={{{#AppIdGuid}}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppPublisher}
AppPublisherURL={#AppUrl}
AppSupportURL={#AppUrl}/issues
AppUpdatesURL={#AppUrl}/releases
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=..\dist
OutputBaseFilename={#OutputBase}
SetupIconFile=..\blood\icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName} {#AppVersion}
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
CloseApplications=yes
MinVersion=10.0

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"
Name: "startup"; Description: "Start OpenShelf Blood when I sign in"; GroupDescription: "Startup:"; Flags: unchecked

[Files]
Source: "..\dist\OpenShelf-Blood-portable\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"; Comment: "Open the OpenShelf Blood web UI"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon
Name: "{userstartup}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: startup

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; Stop only the Blood launcher and server: both image names are distinct from
; the JS OpenShelf.exe / node.exe, so the JS version is never touched.
Filename: "{sys}\taskkill.exe"; Parameters: "/T /F /IM ""{#AppExe}"""; Flags: runhidden skipifdoesntexist; RunOnceId: "StopBloodLauncher"
Filename: "{sys}\taskkill.exe"; Parameters: "/T /F /IM ""{#ServerExe}"""; Flags: runhidden skipifdoesntexist; RunOnceId: "StopBloodServer"

[UninstallDelete]
; Same policy as the JS uninstaller: remove the store/settings and the
; thumbnail cache, leave the logs and the user's media alone.
Type: files; Name: "{localappdata}\{#DataDirName}\sortstore.json"
Type: files; Name: "{localappdata}\{#DataDirName}\sortstore.json.tmp"
Type: files; Name: "{localappdata}\{#DataDirName}\sortstore.json.bak*"
Type: filesandordirs; Name: "{localappdata}\{#DataDirName}\thumbs"

[Code]
var
  JsPage: TInputOptionWizardPage;
  JsFound: Boolean;
  JsDir: String;
  ReplaceJs: Boolean;

function JsRegKey: String;
begin
  Result := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\' + '{#JsAppId}' + '_is1';
end;

{ Find an installed JavaScript OpenShelf: its uninstall registry key first,
  then the default install folder. }
function DetectJsInstall(out Dir: String): Boolean;
var
  Loc: String;
  Key: String;
begin
  Result := False;
  Dir := '';
  Key := JsRegKey;
  if RegKeyExists(HKCU, Key) then
  begin
    Loc := '';
    if not RegQueryStringValue(HKCU, Key, 'InstallLocation', Loc) then
      RegQueryStringValue(HKCU, Key, 'Inno Setup: App Path', Loc);
    Loc := RemoveBackslashUnlessRoot(Loc);
    if (Loc <> '') and DirExists(Loc) then
    begin
      Dir := Loc;
      Result := True;
    end;
  end;
  if not Result then
  begin
    Loc := ExpandConstant('{#JsFallbackDir}');
    if DirExists(Loc) and (FileExists(AddBackslash(Loc) + 'OpenShelf.exe') or
       FileExists(AddBackslash(Loc) + 'server.js') or FileExists(AddBackslash(Loc) + 'unins000.exe')) then
    begin
      Dir := Loc;
      Result := True;
    end;
  end;
  if not Result then Dir := '';
end;

{ --- tiny JSON helpers (the store is a single JSON document) --- }

function FindSub(const S, Sub: String; FromPos: Integer): Integer;
var
  I, J, N, M: Integer;
  Ok: Boolean;
begin
  Result := 0;
  N := Length(S);
  M := Length(Sub);
  if (M = 0) or (FromPos < 1) then Exit;
  I := FromPos;
  while I <= N - M + 1 do
  begin
    Ok := True;
    J := 1;
    while (J <= M) and (S[I + J - 1] = Sub[J]) do
      J := J + 1;
    if J > M then
    begin
      Result := I;
      Exit;
    end;
    I := I + 1;
  end;
end;

function SkipWs(const S: String; P: Integer): Integer;
begin
  Result := P;
  while (Result <= Length(S)) and ((S[Result] = ' ') or (S[Result] = Chr(9)) or
        (S[Result] = Chr(10)) or (S[Result] = Chr(13))) do
    Result := Result + 1;
end;

function ReadJsonString(const S: String; P: Integer; out Value: String; out NextPos: Integer): Boolean;
var
  C: Char;
begin
  Result := False;
  Value := '';
  NextPos := P;
  if (P < 1) or (P > Length(S)) or (S[P] <> '"') then Exit;
  P := P + 1;
  while P <= Length(S) do
  begin
    C := S[P];
    if C = '"' then
    begin
      NextPos := P + 1;
      Result := True;
      Exit;
    end;
    if C = '\' then
    begin
      P := P + 1;
      if P > Length(S) then Exit;
      C := S[P];
      if C = 'n' then Value := Value + Chr(10)
      else if C = 'r' then Value := Value + Chr(13)
      else if C = 't' then Value := Value + Chr(9)
      else if C = 'u' then P := P + 4
      else Value := Value + C;
    end
    else
      Value := Value + C;
    P := P + 1;
  end;
end;

function FindJsonKeyValue(const S, Key: String; FromPos: Integer): Integer;
var
  P, Q: Integer;
begin
  Result := 0;
  P := FromPos;
  while True do
  begin
    P := FindSub(S, '"' + Key + '"', P);
    if P = 0 then Exit;
    Q := SkipWs(S, P + Length(Key) + 2);
    if (Q <= Length(S)) and (S[Q] = ':') then
    begin
      Result := SkipWs(S, Q + 1);
      Exit;
    end;
    P := P + 1;
  end;
end;

function JsonStringValue(const S, Key: String): String;
var
  P, Next: Integer;
  V: String;
begin
  Result := '';
  P := FindJsonKeyValue(S, Key, 1);
  if (P > 0) and (P <= Length(S)) and (S[P] = '"') then
  begin
    if ReadJsonString(S, P, V, Next) then Result := V;
  end;
end;

function JsonEscape(const S: String): String;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if C = '\' then Result := Result + '\\'
    else if C = '"' then Result := Result + '\"'
    else if C = Chr(9) then Result := Result + '\t'
    else if C = Chr(10) then Result := Result + '\n'
    else if C = Chr(13) then Result := Result + '\r'
    else Result := Result + C;
  end;
end;

function ResolvePath(const BaseDir, P: String): String;
var
  S: String;
begin
  S := P;
  StringChangeEx(S, '/', '\', True);
  if (Length(S) >= 2) and (S[2] = ':') then
    Result := S
  else if (Length(S) >= 2) and (S[1] = '\') and (S[2] = '\') then
    Result := S
  else if (Length(S) >= 1) and (S[1] = '\') then
    Result := Copy(BaseDir, 1, 2) + S
  else
    Result := AddBackslash(BaseDir) + S;
end;

function NormalizeRootId(const P: String): String;
var
  S: String;
begin
  S := P;
  StringChangeEx(S, '\', '/', True);
  S := LowerCase(S);
  while (Length(S) > 3) and (S[Length(S)] = '/') do
    Delete(S, Length(S), 1);
  Result := S;
end;

function BaseNameOf(const P: String): String;
var
  S: String;
  I: Integer;
begin
  S := P;
  StringChangeEx(S, '/', '\', True);
  while (Length(S) > 1) and (S[Length(S)] = '\') do
    Delete(S, Length(S), 1);
  I := Length(S);
  while (I > 0) and (S[I] <> '\') do
    I := I - 1;
  Result := Copy(S, I + 1, Length(S) - I);
  if Result = '' then Result := S;
end;

{ Where the installed JS OpenShelf keeps its sort store: its config file's
  storeFile if one exists (resolved against the app folder, as the JS server
  does), else sortstore.json in the app folder. }
function JsStorePath(const Dir: String): String;
var
  Cfg, Val: String;
  Raw: AnsiString;
begin
  Result := AddBackslash(Dir) + 'sortstore.json';
  Cfg := AddBackslash(Dir) + 'openshelf.config.json';
  if FileExists(Cfg) then
  begin
    if LoadStringFromFile(Cfg, Raw) then
    begin
      Val := JsonStringValue(Utf8Decode(Raw), 'storeFile');
      if Val <> '' then Result := ResolvePath(Dir, Val);
    end;
  end;
end;

{ Read the string/object roots from a JS config file's "roots" array. }
function ReadConfigRoots(const Text: String; Roots: TStringList): Boolean;
var
  P, E, Next, Depth, ObjStart: Integer;
  V: String;
  C: Char;
begin
  Result := False;
  P := FindJsonKeyValue(Text, 'roots', 1);
  if P = 0 then
  begin
    Result := True; { no roots key: nothing to carry over }
    Exit;
  end;
  if (P > Length(Text)) or (Text[P] <> '[') then Exit;
  P := P + 1;
  while P <= Length(Text) do
  begin
    P := SkipWs(Text, P);
    if P > Length(Text) then Exit;
    C := Text[P];
    if C = ']' then
    begin
      Result := True;
      Exit;
    end;
    if C = ',' then
    begin
      P := P + 1;
      Continue;
    end;
    if C = '"' then
    begin
      if not ReadJsonString(Text, P, V, Next) then Exit;
      if V <> '' then Roots.Add(V);
      P := Next;
    end
    else if C = '{' then
    begin
      ObjStart := P;
      Depth := 0;
      E := P;
      while E <= Length(Text) do
      begin
        if Text[E] = '"' then
        begin
          if not ReadJsonString(Text, E, V, Next) then Exit;
          E := Next;
          Continue;
        end;
        if Text[E] = '{' then Depth := Depth + 1
        else if Text[E] = '}' then
        begin
          Depth := Depth - 1;
          if Depth = 0 then
          begin
            E := E + 1;
            Break;
          end;
        end;
        E := E + 1;
      end;
      if Depth <> 0 then Exit;
      V := JsonStringValue(Copy(Text, ObjStart, E - ObjStart), 'path');
      if V <> '' then Roots.Add(V);
      P := E;
    end
    else
      Exit;
  end;
end;

{ Append config-file roots that the store does not already list. }
function MergeConfigRoots(const StoreText, ConfigText: String; out Merged: String; out Err: String): Boolean;
var
  Roots, Ids: TStringList;
  I, ArrStart, Scan, E, Next, Depth: Integer;
  V, Id, Path, Name, Add, ArrText: String;
begin
  Result := False;
  Merged := StoreText;
  Err := '';
  Roots := TStringList.Create;
  Ids := TStringList.Create;
  try
    if not ReadConfigRoots(ConfigText, Roots) then
    begin
      Err := 'could not parse the roots list in openshelf.config.json';
      Exit;
    end;
    if Roots.Count = 0 then
    begin
      Result := True;
      Exit;
    end;
    ArrStart := FindJsonKeyValue(StoreText, 'roots', 1);
    if (ArrStart = 0) or (ArrStart > Length(StoreText)) or (StoreText[ArrStart] <> '[') then
    begin
      Err := 'the OpenShelf store has no roots list';
      Exit;
    end;
    Depth := 0;
    E := ArrStart;
    while E <= Length(StoreText) do
    begin
      if StoreText[E] = '"' then
      begin
        if not ReadJsonString(StoreText, E, V, Next) then
        begin
          Err := 'the OpenShelf store is not valid JSON';
          Exit;
        end;
        E := Next;
        Continue;
      end;
      if StoreText[E] = '[' then Depth := Depth + 1
      else if StoreText[E] = ']' then
      begin
        Depth := Depth - 1;
        if Depth = 0 then Break;
      end;
      E := E + 1;
    end;
    if (E > Length(StoreText)) or (StoreText[E] <> ']') then
    begin
      Err := 'the OpenShelf store has an unterminated roots list';
      Exit;
    end;
    ArrText := Copy(StoreText, ArrStart, E - ArrStart + 1);
    { collect existing root ids }
    Scan := 2;
    while Scan <= Length(ArrText) do
    begin
      Scan := FindJsonKeyValue(ArrText, 'id', Scan);
      if Scan = 0 then Break;
      if ArrText[Scan] = '"' then
      begin
        if not ReadJsonString(ArrText, Scan, V, Next) then Break;
        Ids.Add(LowerCase(V));
        Scan := Next;
      end
      else
        Scan := Scan + 1;
    end;
    Add := '';
    for I := 0 to Roots.Count - 1 do
    begin
      Path := Roots.Strings[I];
      Id := NormalizeRootId(Path);
      if Ids.IndexOf(LowerCase(Id)) < 0 then
      begin
        Ids.Add(LowerCase(Id));
        Name := BaseNameOf(Path);
        if Add <> '' then Add := Add + ',';
        Add := Add + '{"id":"' + JsonEscape(Id) + '","path":"' + JsonEscape(Path) +
               '","name":"' + JsonEscape(Name) + '"}';
      end;
    end;
    if Add = '' then
    begin
      Result := True;
      Exit;
    end;
    if Trim(Copy(ArrText, 2, Length(ArrText) - 2)) = '' then
      Merged := Copy(StoreText, 1, E - 1) + Add + Copy(StoreText, E, Length(StoreText))
    else
      Merged := Copy(StoreText, 1, E - 1) + ',' + Add + Copy(StoreText, E, Length(StoreText));
    Result := True;
  finally
    Roots.Free;
    Ids.Free;
  end;
end;

{ Copy the JS library folders, sort settings and thumbnail settings into the
  Blood data dir and verify the copy. An existing Blood store is backed up
  first. Returns False (with Err set) without touching the JS install. }
function CopyJsDataToBlood(const JsDir: String; out Err: String): Boolean;
var
  SrcStore, CfgPath, StoreText, Merged, DstDir, DstStore, TmpStore, Backup, Stamp, WantMd5: String;
  SrcBytes, CfgBytes, OutBytes, OrigBytes: AnsiString;
  I: Integer;
begin
  Result := False;
  Err := '';
  Backup := '';
  SrcStore := JsStorePath(JsDir);
  DstDir := ExpandConstant('{localappdata}\{#DataDirName}');
  DstStore := AddBackslash(DstDir) + 'sortstore.json';

  if not FileExists(SrcStore) then
  begin
    { No store: nothing to carry over. }
    Result := True;
    Exit;
  end;

  if not LoadStringFromFile(SrcStore, SrcBytes) then
  begin
    Err := 'could not read ' + SrcStore;
    Exit;
  end;
  StoreText := Utf8Decode(SrcBytes);
  if (Length(StoreText) < 2) or (StoreText[1] <> '{') or
     (FindSub(StoreText, '"version"', 1) = 0) or (FindSub(StoreText, '"folders"', 1) = 0) then
  begin
    Err := SrcStore + ' is not an OpenShelf sort store';
    Exit;
  end;

  CfgPath := AddBackslash(JsDir) + 'openshelf.config.json';
  if FileExists(CfgPath) then
  begin
    if LoadStringFromFile(CfgPath, CfgBytes) then
    begin
      if not MergeConfigRoots(StoreText, Utf8Decode(CfgBytes), Merged, Err) then Exit;
      StoreText := Merged;
    end;
  end;

  OutBytes := Utf8Encode(StoreText);
  WantMd5 := GetMD5OfString(OutBytes);

  if not ForceDirectories(DstDir) then
  begin
    Err := 'could not create ' + DstDir;
    Exit;
  end;

  if FileExists(DstStore) then
  begin
    if not LoadStringFromFile(DstStore, OrigBytes) then
    begin
      Err := 'could not read the existing Blood store ' + DstStore;
      Exit;
    end;
    Stamp := GetDateTimeString('yyyymmdd-hhnnss', '-', ':');
    Backup := DstStore + '.bak-' + Stamp;
    I := 1;
    while FileExists(Backup) do
    begin
      I := I + 1;
      Backup := DstStore + '.bak-' + Stamp + '-' + IntToStr(I);
    end;
    if not CopyFile(DstStore, Backup, False) then
    begin
      Backup := '';
      Err := 'could not back up the existing Blood store';
      Exit;
    end;
    if GetMD5OfFile(Backup) <> GetMD5OfString(OrigBytes) then
    begin
      Err := 'could not verify the backup of the existing Blood store';
      Exit;
    end;
  end;

  TmpStore := DstStore + '.tmp';
  if not SaveStringToFile(TmpStore, OutBytes, False) then
  begin
    Err := 'could not write ' + TmpStore;
    Exit;
  end;
  if GetMD5OfFile(TmpStore) <> WantMd5 then
  begin
    DeleteFile(TmpStore);
    Err := 'could not verify the copied store';
    Exit;
  end;
  if FileExists(DstStore) then DeleteFile(DstStore);
  if not CopyFile(TmpStore, DstStore, False) then
  begin
    if Backup <> '' then CopyFile(Backup, DstStore, False);
    DeleteFile(TmpStore);
    Err := 'could not move the copied store into place';
    Exit;
  end;
  DeleteFile(TmpStore);
  if GetMD5OfFile(DstStore) <> WantMd5 then
  begin
    if Backup <> '' then CopyFile(Backup, DstStore, False) else DeleteFile(DstStore);
    Err := 'could not verify the copied store';
    Exit;
  end;
  Result := True;
end;

{ Stop the JS launcher and its node server only (matched by executable path /
  command line inside the JS folder), never other node processes. Writes the
  remaining matching process count to a temp file. }
function StopJsApp(const JsDir: String): Boolean;
var
  Ps, JsEsc, Tmp, OutText: String;
  RawOut: AnsiString;
  Code: Integer;
  Filter: String;
begin
  Result := False;
  JsEsc := JsDir;
  StringChangeEx(JsEsc, '''', '''''', True);
  Tmp := ExpandConstant('{tmp}\osblood-jsrunning.txt');
  DeleteFile(Tmp);
  Filter := '$d = ''' + JsEsc + '''; ' +
    '$f = { ($_.Name -ieq ''OpenShelf.exe'' -and $_.ExecutablePath -and $_.ExecutablePath.StartsWith($d + ''\'', [StringComparison]::OrdinalIgnoreCase)) -or ' +
    '($_.Name -ieq ''node.exe'' -and (($_.ExecutablePath -and $_.ExecutablePath -ieq ($d + ''\node.exe'')) -or ($_.CommandLine -and $_.CommandLine.IndexOf($d + ''\server.js'', [StringComparison]::OrdinalIgnoreCase) -ge 0))) }; ' +
    '$m = @(Get-CimInstance Win32_Process | Where-Object $f); ' +
    'for ($i = 0; $i -lt 20 -and $m.Count -gt 0; $i++) { ' +
    '$m | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; ' +
    'Start-Sleep -Milliseconds 250; ' +
    '$m = @(Get-CimInstance Win32_Process | Where-Object $f) }; ' +
    'Set-Content -LiteralPath ''' + Tmp + ''' -Value $m.Count -Encoding ASCII';
  Ps := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' + Filter + '"';
  Exec('powershell.exe', Ps, '', SW_HIDE, ewWaitUntilTerminated, Code);
  if LoadStringFromFile(Tmp, RawOut) then
  begin
    OutText := Trim(Utf8Decode(RawOut));
    Result := (OutText = '0');
  end;
  DeleteFile(Tmp);
end;

{ Run the JS uninstaller silently and wait for it to finish. }
function UninstallJs(const JsDir: String; out Err: String): Boolean;
var
  Unins, Key: String;
  Code, I: Integer;
begin
  Result := False;
  Err := '';
  if not StopJsApp(JsDir) then
  begin
    Err := 'OpenShelf (JavaScript) is still running';
    Exit;
  end;
  Unins := AddBackslash(JsDir) + 'unins000.exe';
  if not FileExists(Unins) then
  begin
    Err := 'uninstaller not found at ' + Unins;
    Exit;
  end;
  if not Exec(Unins, '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART', '', SW_HIDE, ewWaitUntilTerminated, Code) then
  begin
    Err := 'could not start ' + Unins;
    Exit;
  end;
  Key := JsRegKey;
  for I := 1 to 240 do
  begin
    if (not RegKeyExists(HKCU, Key)) and (not FileExists(Unins)) then
    begin
      Result := True;
      Exit;
    end;
    Sleep(250);
  end;
  Err := 'the OpenShelf uninstaller did not finish';
end;

{ Stop a running OpenShelf Blood from this install folder (launcher and its
  server, matched by executable path) so an upgrade over a running copy
  proceeds without a manual exit. Only processes inside the app folder are
  touched; the JS OpenShelf.exe / node.exe are never matched. }
function StopRunningApp(out Err: String): Boolean;
var
  Ps, AppEsc, Tmp, OutText, Filter: String;
  RawOut: AnsiString;
  Code: Integer;
begin
  Result := False;
  Err := '';
  AppEsc := ExpandConstant('{app}');
  StringChangeEx(AppEsc, '''', '''''', True);
  Tmp := ExpandConstant('{tmp}\osblood-running.txt');
  DeleteFile(Tmp);
  Filter := '$d = ''' + AppEsc + '''; ' +
    '$f = { ($_.Name -ieq ''{#AppExe}'' -or $_.Name -ieq ''{#ServerExe}'') -and $_.ExecutablePath -and $_.ExecutablePath.StartsWith($d + ''\'', [StringComparison]::OrdinalIgnoreCase) }; ' +
    '$m = @(Get-CimInstance Win32_Process | Where-Object $f); ' +
    'for ($i = 0; $i -lt 20 -and $m.Count -gt 0; $i++) { ' +
    '$m | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }; ' +
    'Start-Sleep -Milliseconds 250; ' +
    '$m = @(Get-CimInstance Win32_Process | Where-Object $f) }; ' +
    'Set-Content -LiteralPath ''' + Tmp + ''' -Value $m.Count -Encoding ASCII';
  Ps := '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "' + Filter + '"';
  Exec('powershell.exe', Ps, '', SW_HIDE, ewWaitUntilTerminated, Code);
  if LoadStringFromFile(Tmp, RawOut) then
  begin
    OutText := Trim(Utf8Decode(RawOut));
    Result := (OutText = '0');
  end;
  DeleteFile(Tmp);
  if not Result then Err := 'OpenShelf Blood is still running';
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Err: String;
begin
  Result := '';
  if not StopRunningApp(Err) then Result := Err;
end;

function InitializeSetup: Boolean;
begin
  { Runs for silent installs too: silent installs always default to separate. }
  JsFound := DetectJsInstall(JsDir);
  ReplaceJs := False;
  #ifdef TestForceReplace
  if JsFound then ReplaceJs := True;
  #endif
  Result := True;
end;

procedure InitializeWizard;
begin
  JsPage := nil;
  if JsFound then
  begin
    JsPage := CreateInputOptionPage(wpSelectTasks,
      'OpenShelf is already installed',
      'Choose how to install OpenShelf Blood',
      'OpenShelf (the JavaScript version) is installed on this PC. You can keep both, or replace it with OpenShelf Blood.',
      True, False);
    JsPage.Add('Install OpenShelf Blood separately (keep OpenShelf)');
    JsPage.Add('Replace OpenShelf with OpenShelf Blood (copy library folders, sort and thumbnail settings, then uninstall OpenShelf)');
    if ReplaceJs then JsPage.Values[1] := True else JsPage.Values[0] := True;
  end;
end;

function ShouldSkipPage(PageID: Integer): Boolean;
begin
  if (JsPage <> nil) and (PageID = JsPage.ID) then
    Result := not JsFound
  else
    Result := False;
end;

function NextButtonClick(CurPageID: Integer): Boolean;
begin
  Result := True;
  if (JsPage <> nil) and (CurPageID = JsPage.ID) then
    ReplaceJs := JsPage.Values[1];
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Err: String;
begin
  if (CurStep = ssPostInstall) and ReplaceJs and JsFound then
  begin
    if CopyJsDataToBlood(JsDir, Err) then
    begin
      if not UninstallJs(JsDir, Err) then
      begin
        if not WizardSilent then
          MsgBox('OpenShelf Blood was installed, but the old OpenShelf could not be uninstalled: ' + Err +
                 Chr(13) + Chr(10) + Chr(13) + Chr(10) + 'It is still installed; you can remove it from Apps & features.',
                 mbInformation, MB_OK);
      end;
    end
    else
    begin
      if not WizardSilent then
        MsgBox('OpenShelf Blood was installed, but copying your OpenShelf settings failed: ' + Err +
               Chr(13) + Chr(10) + Chr(13) + Chr(10) + 'The old OpenShelf was left installed and untouched.',
               mbError, MB_OK);
    end;
  end;
end;
