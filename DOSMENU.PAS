program DOSMenu;
{$M 16384,0,4096}

uses Crt, Dos;

const
  MaxApps  = 100;
  DataFile = 'menu.txt';
  MenuCol  = 1;

  TextMem = $B800;
  TitleLen = 25;

type
  TApp = record
    Title: string[40];
    Folder: string[8];
    ExeFile: string[12];
    IsBatch: boolean;
    IsSeries: boolean;
    FirstIndex, LastIndex: Integer;
  end;

  VideoLocation = record
    VideoData: char;
    VideoAttr: byte;
  end;

var
  Apps, seriesApps: array[0 .. MaxApps - 1] of TApp;
  AppCount, SelectedAppIndex, lastSelected: Integer;
  visibleSubMenu, selectedSeriesIndex: integer;
  subMenuLeft: Byte;
  RLHasPushback: boolean;
  RLPushback: char;
  ItemsPerCol, MenuTop: Byte;
  MenuTitle, MainPath: String;

  function GetDefaultDrive: byte; assembler;
  asm
    Mov Ah, $19
    Int $21
    Inc Al
  end;

  procedure SetDefaultDrive(Drive: byte); assembler;
  asm
    Mov Ah, $0E
    Mov Dl, Drive
    Dec Dl
    Int $21
  end;

  Procedure HideCursor;assembler;
  Asm
    Mov Ax, $0100;
    Mov Cx, $2607;
    Int $10;
  End;

  Procedure ShowCursor;assembler;
  Asm
    Mov Ax, $0100;
    Mov Cx, $0506;
    Int $10;
  End;

  procedure WriteAt(X, Y: byte; N: string; F, B, Col: byte);
  var
    I: byte;
    VideoPtr: ^VideoLocation;
  begin
    VideoPtr := Ptr(TEXTMEM, 2 * (Col * (Y - 1) + (X - 1)));
    for I := 1 to Length(N) do begin
      VideoPtr^.VideoData := N[i];
      VideoPtr^.VideoAttr := (B shl 4) + F;
      Inc(VideoPtr);
    end;
  end;

  procedure WriteEntry(app: TApp; start, index, leftCol: byte);
  var
    X, Y: byte;
    selected: boolean;
  begin
    if visibleSubMenu >= 0 then begin
      selected := (index = selectedSeriesIndex);
      X := leftCol + 2;
      Y := MenuTop + 1 + (index - start) + 3;
    end else begin
      selected := (index = SelectedAppIndex);
      X := leftCol + 2 + ((index div ItemsPerCol) * (TitleLen + 1));
      Y := MenuTop + 1 + ((index - start) mod ItemsPerCol);
    end;

    if app.IsSeries then begin
      { add right arrow to indicate submenu } 
      if selected then
        WriteAt(X, Y, app.Title + ' ' + #16, Yellow, Black, 80)
      else
        WriteAt(X, Y, app.Title + ' ' + #16, DarkGray, Black, 80);
      Exit;
    end;

    if selected then
      WriteAt(X, Y, app.Title, White, Blue, 80)
    else
      WriteAt(X, Y, app.Title, LightGray, Black, 80);
  end;

  procedure SelectNextEntry(delta: shortint);
  var
    step: shortint;
  begin
    if delta < 0 then
      step := -1
    else
      step := 1;

    if visibleSubMenu >= 0 then begin
      Inc(selectedSeriesIndex, delta);
      
      if selectedSeriesIndex < Apps[visibleSubMenu].FirstIndex then
        selectedSeriesIndex := Apps[visibleSubMenu].LastIndex
      else if selectedSeriesIndex > Apps[visibleSubMenu].LastIndex then
        selectedSeriesIndex := Apps[visibleSubMenu].FirstIndex;
      Exit;
    end;

    SelectedAppIndex := SelectedAppIndex + delta;
    if SelectedAppIndex < 0 then
      SelectedAppIndex := AppCount
    else if SelectedAppIndex > AppCount then
      SelectedAppIndex := 0;
  end;

  procedure DoWindow(X1, Y1, X2, Y2: integer; Title: string; color, backColor: byte);
  const
    ChH  = #196;  { CP437 single horizontal }
    ChV  = #179;  { CP437 single vertical }
    ChTL = #218;  { CP437 top-left corner }
    ChTR = #191;  { CP437 top-right corner }
    ChBL = #192;  { CP437 bottom-left corner }
    ChBR = #217;  { CP437 bottom-right corner }
  var
    I, J: integer;
  begin
    if Length(Title) >= Abs(X2 - X1) then
      Exit;

    for I := X1 + 1 to X2 - 1 do begin
      Writeat(I, Y1, ChH, color, backColor, 80);
      Writeat(I, Y2, ChH, color, backColor, 80);
    end;

    for I := Y1 + 1 to Y2 - 1 do begin
      Writeat(X1, I, ChV, color, backColor, 80);
      Writeat(X2, I, ChV, color, backColor, 80);
    end;

    Writeat(X1, Y1, ChTL, color, backColor, 80);
    Writeat(X1, Y2, ChBL, color, backColor, 80);
    Writeat(X2, Y1, ChTR, color, backColor, 80);
    Writeat(X2, Y2, ChBR, color, backColor, 80);

    Title := ' ' + Title + ' ';
    Writeat(((X1 + X2 + 1) div 2) - (Length(Title) div 2), Y1, Title, color, backColor, 80);
    {Writeat((X1 + X2 - Length(Title) div 2), Y1, ChH + ' ' + Title + ' ', color, backColor, 80);}

    {remove window background}
    for I := X1 + 1 to X2 - 1 do
      for J := Y1 + 1 to Y2 - 1 do
        Writeat(I, J, ' ', color, backColor, 80);
  end;

  procedure DrawMenu;
  var
    i: integer;
  begin
    for i := 0 to AppCount do
      WriteEntry(Apps[i], 0, i, MenuCol);

    WriteAt(19, 25, '[' + #24 + '/' + #25 + '] Select   [Enter] Launch   [Esc] Quit', LightGray, Black, 80);
  end;

  procedure DrawSubMenu(appIndex: integer; redrawMenu: boolean);
  var
    i, appCount, width: Byte;
  begin
    visibleSubMenu := appIndex;
    appCount := apps[appIndex].LastIndex - apps[appIndex].FirstIndex + 1;

    width := 0;
    for i := apps[appIndex].FirstIndex to apps[appIndex].LastIndex do
      if Length(seriesApps[i].Title) > width then
        width := Length(seriesApps[i].Title);

    if width <= Length(apps[appIndex].Title) then
      width := Length(apps[appIndex].Title);

    Inc(width, 2);
    subMenuLeft := (80 - width) div 2;
    if redrawMenu then
      { add an empty line, too }
      DoWindow(subMenuLeft, MenuTop + 2, subMenuLeft + width + 1, MenuTop + 2 + appCount + 2, apps[appIndex].Title,
        Yellow, Black);

    for i := 0 to appCount - 1 do
      WriteEntry(
        seriesApps[apps[appIndex].FirstIndex + i],
        apps[appIndex].FirstIndex,
        apps[appIndex].FirstIndex + i,
        subMenuLeft
      );
      { WriteAt(subMenuLeft + 2, MenuTop + 3 + i, seriesApps[selectedSeriesIndex + i].Title, LightGray, Black, 80);}
  end;

  function IsBatchFile(const FileName: string): boolean;
  var
    len: byte;
  begin
    IsBatchFile := False;
    len := Length(FileName);
    if (UpCase(FileName[Len - 2]) = 'B')  and (UpCase(FileName[Len - 1]) = 'A') and (UpCase(FileName[Len]) = 'T') then
      IsBatchFile := True;
  end;

  function Trim(const S: string): string;
  var
    I, start, finish: byte;
  begin
    start := 0;
    finish := 0;
    for i := 1 to Length(S) do
      if not (S[I] in [#0..#32]) then begin
        start := I;
        Break;
      end;

    for i := Length(S) downto 1 do
      if not (S[I] in [#0..#32]) then begin
        finish := I;
        Break;
      end;

    Trim := Copy(S, start, finish - start + 1);
  end;

  function ReadLineAnyEOL(var F: Text; var S: string): boolean;
  var
    C: char;
  begin
    S := '';

    if RLHasPushback then begin
      C := RLPushback;
      RLHasPushback := False;
    end else begin
      if EOF(F) then begin
        ReadLineAnyEOL := False;
        Exit;
      end;
      Read(F, C);
    end;

    while True do begin
      if (C = #10) or (C = #13) then begin
        if (C = #13) and (not EOF(F)) then begin
          Read(F, C);
          if C <> #10 then begin
            RLHasPushback := True;
            RLPushback := C;
          end;
        end;
        Break;
      end;

      if (S <> '') or (C <> ' ') then { skip leading spaces}
        S := S + C;

      if EOF(F) then
        Break;
      Read(F, C);
    end;

    S := Trim(S);
    ReadLineAnyEOL := True;
  end;

  function isMenuBehavior(line: String): boolean;
  begin
    isMenuBehavior := false;

    if (Line[1] = '*') and (AppCount < 0) then begin
      MenuTitle := Copy(Line, 2, 255);
      isMenuBehavior := true;
    end;

    if (Line[1] = '=') and (AppCount < 0) then begin
      MainPath := Copy(Line, 2, 255);
      if MainPath[Length(MainPath)] <> '\' then
        MainPath := MainPath + '\';
      isMenuBehavior := true;
    end;
  end;

  procedure LoadApps;
  var
    F: Text;
    Line: string;
    i, P, hasMain, secondaryIndex: Integer;
  begin
    AppCount := -1;
    Assign(F, DataFile);
    {$I-}
    Reset(F);
    {$I+}
    i := IOResult;
    if i <> 0 then begin
      Str(i, line);
      Write('Error ' + line + ': cannot open ' + DataFile);
      Halt(1);
    end;

    hasMain := -1;
    secondaryIndex := -1;
    while (not EOF(F)) and (AppCount < MaxApps) do begin
      ReadLineAnyEOL(F, Line);

      { skip blank lines and indented lines at top level }
      if (Line = '') then
        Continue;

      if (Line = '}') then begin
        hasMain := -1;
        Continue;
      end;

      if isMenuBehavior(Line) then
        Continue;

      if hasMain < 0 then begin
        Inc(AppCount);
        Apps[AppCount].Title := Line;
      end else begin
        Inc(secondaryIndex);
        seriesApps[secondaryIndex].Title := Line;
      end;

      if not EOF(F) then begin
        ReadLineAnyEOL(F, Line);

        i := 1;
        while (i <= Length(Line)) and (Line[i] = ' ') do
          Inc(i);

        Line := Copy(Line, i, 255);
        P := Pos(' ', Line);
        if P < 0 then begin
          Write('Error: invalid line in ' + DataFile + ': ' + Line);
          Halt(1);
        end;

        { if this is a secondary entry, add it to the seriesApps list and link it to the main entry }
        if hasMain >= 0 then begin
          seriesApps[secondaryIndex].Folder := Copy(Line, 1, P - 1);
          seriesApps[secondaryIndex].ExeFile := Copy(Line, P + 1, 255);

          Apps[hasMain].LastIndex := secondaryIndex;
          Continue;
        end;

        Apps[AppCount].Folder := Copy(Line, 1, P - 1);
        Apps[AppCount].ExeFile := Copy(Line, P + 1, 255);

        Apps[AppCount].LastIndex := hasMain;

        Apps[AppCount].IsBatch := IsBatchFile(Apps[AppCount].ExeFile);
        Apps[AppCount].IsSeries := (Apps[AppCount].ExeFile = '{');

        if Apps[AppCount].IsSeries then begin
          hasMain := AppCount;
          Apps[hasMain].FirstIndex := secondaryIndex + 1;
        end;
      end;
    end;

    Close(F);

    if AppCount < 0 then begin
      Write('DOSMenu: No entries found in ', DataFile);
      Halt;
    end;

    ItemsPerCol := (AppCount div 3) + 1;
    MenuTop := 2;
  end;

  procedure LaunchApp;
  var
    SaveDir, CurrentDir, commandLine: string;
    App: TApp;
    SaveHeapEnd: Pointer;
    SaveDrive: byte;
  begin
    if visibleSubMenu >= 0 then
      App := seriesApps[selectedSeriesIndex]
    else
      App := Apps[SelectedAppIndex];

    if App.IsSeries then begin
      selectedSeriesIndex := apps[SelectedAppIndex].FirstIndex;
      DrawSubMenu(SelectedAppIndex, true);
      Exit;
    end;

    SaveDrive := GetDefaultDrive;
    GetDir(0, SaveDir);

    SetDefaultDrive(3);

    {$I-}
    ChDir(MainPath + App.Folder);
    {$I+}
    if IOResult <> 0 then begin
      SetDefaultDrive(SaveDrive);
      WriteAt(1, 24, 'Error: folder "' + App.Folder + '" not found. Press any key...', LightRed, Black, 80);
      ReadKey;
      Exit;
    end;

    { Release memory block to DOS so child program can load. }
    SaveHeapEnd := HeapEnd;
    HeapEnd := HeapPtr;

    ClrScr;

    WriteLn('Running ' + App.ExeFile + '...');

    SwapVectors;
    if App.IsBatch then begin
      GetDir(0, CurrentDir);
      commandLine := MainPath + App.Folder + '\' + App.ExeFile;
      WriteLn('DOS drive: ', Chr(Ord('A') + GetDefaultDrive - 1), ':');
      WriteLn('DOS dir: ', CurrentDir);
      WriteLn('BATCH FILE: ' + commandLine);

      ReadLn;
      Exec('Z:\COMMAND.COM', '/C ' + commandLine);
      ReadLn;
    end
    else begin
      WriteLn('Executing: ' + App.ExeFile);
      Exec(App.ExeFile, '');
    end;
    SwapVectors;

    HeapEnd := SaveHeapEnd;

    SetDefaultDrive(SaveDrive);

    if DosError <> 0 then
      Write('Dos error #', DosError, ' launching ', App.ExeFile)
    else
      Halt(0);

  end;

  procedure BringPathHome;
  var
    i: byte;
    path: String;
  begin
    path := ParamStr(0);

    for i := Length(path) downto 1 do
    if Path[i] in ['\', '/'] then begin
      path := Copy(path, 1, i);
      Break;
    end;
    
    ChDir(path);
  end;

  procedure InitTextMode;
  begin
    TextMode(CO80);
    TextBackground(Black);
    ClrScr;
    HideCursor;
  end;

var
  Key: char;
  Running: boolean;

begin
  BringPathHome;
  InitTextMode;

  MenuTitle := 'Select your game';
  MainPath := 'C:\Games\';
  LoadApps;

  visibleSubMenu := -1;
  SelectedAppIndex := -1;
  lastSelected := -1;
  SelectNextEntry(1);
  Running := True;

  visibleSubMenu := MAXINT; { force first window-drawing}

  while Running do begin
    if (SelectedAppIndex <> lastSelected) or (visibleSubMenu = MAXINT) then begin
      if visibleSubMenu = MAXINT then begin
        ClrScr;
        DoWindow(MenuCol, MenuTop - 1, 80, MenuTop + ItemsPerCol + 1, MenuTitle, White, Black);
      end;

      visibleSubMenu := -1;

      DrawMenu;
      lastSelected := SelectedAppIndex;
    end;

    if visibleSubMenu >= 0 then
      DrawSubMenu(visibleSubMenu, false);

    Key := ReadKey;
    if Key = #0 then begin
      Key := ReadKey;
      case Key of
        #72:
          SelectNextEntry(-1);

        #80:
          SelectNextEntry(1);

        #77: { right }
          SelectNextEntry(ItemsPerCol);

        #75: { left }
          SelectNextEntry(-ItemsPerCol);
      end;
    end else
      case Key of
        #13: LaunchApp;         { Enter }
        #27:                    { Esc   }
            if visibleSubMenu >= 0 then
              visibleSubMenu := MAXINT
            else
              Running := False;
      end;
  end;

  NormVideo;
end.
