unit UPower4;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants,
  System.Classes, System.Math, Vcl.Graphics, Vcl.Controls, Vcl.Forms,
  Vcl.Dialogs, Vcl.ExtCtrls, Vcl.StdCtrls,
  GDIPAPI, GDIPOBJ, GDIPUTIL;

type
  TGridArray = array [0 .. 5, 0 .. 6] of Integer;

  TForm1 = class(TForm)
    PaintBox1: TPaintBox;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure PaintBox1MouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure FormResize(Sender: TObject);
    procedure Timer1Timer(Sender: TObject);
    procedure PaintBox1MouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
  private
    Grid: TGridArray;
    CurrentPlayer: Integer;
    GdiPlusToken: ULONG_PTR;

    // animation
    Animating: Boolean;
    AnimCol: Integer;
    AnimRowTarget: Integer;
    AnimY: Single;
    AnimSpeed: Single;
    AnimColor: Integer;

    // hover
    HoverCol: Integer;
    // bot delay timer
    BotTimer: TTimer;

    procedure InitGrid;
    procedure DrawBoard(G: TGPGraphics; const R: TRect);
    function DropDiscImmediate(Col: Integer; out RowPlaced: Integer): Boolean;
    function CanDropInColumn(const AGrid: TGridArray; Col: Integer;
      out RowPlaced: Integer): Boolean;
    function CheckWinGrid(const AGrid: TGridArray; Row, Col: Integer): Boolean;
    function CheckWin(Row, Col: Integer): Boolean;
    procedure ShowWinAndReset(Winner: Integer);
    procedure StartDropAnimation(Col, Row, Color: Integer);
    procedure FinishDropAnimation;
    function BotChooseColumn: Integer;
    procedure BotTimerHandler(Sender: TObject);
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}
{ ---------- Initialisation / destruction GDI+ ---------- }

procedure TForm1.FormCreate(Sender: TObject);
var
  StartupInput: GdiplusStartupInput;
  gdipStatus: Status;
begin
  FillChar(StartupInput, SizeOf(StartupInput), 0);
  StartupInput.GdiplusVersion := 1;
  StartupInput.DebugEventCallback := nil;
  StartupInput.SuppressBackgroundThread := False;
  StartupInput.SuppressExternalCodecs := False;

  gdipStatus := GdiplusStartup(GdiPlusToken, @StartupInput, nil);
  if gdipStatus <> Ok then
    raise Exception.CreateFmt('Impossible d''initialiser GDI+ (code %d)',
      [Ord(gdipStatus)]);

  Randomize;
  Timer1.Interval := 12;
  Timer1.Enabled := False;

  BotTimer := TTimer.Create(Self);
  BotTimer.Interval := 350;
  BotTimer.Enabled := False;
  BotTimer.OnTimer := BotTimerHandler;

  HoverCol := -1;
  Animating := False;
  AnimSpeed := 18.0;

  InitGrid;
  CurrentPlayer := 1;
  PaintBox1.Invalidate;
end;

procedure TForm1.FormDestroy(Sender: TObject);
begin
  BotTimer.Free;
  GdiplusShutdown(GdiPlusToken);
end;

{ ---------- Grille et logique du jeu ---------- }

procedure TForm1.InitGrid;
begin
  FillChar(Grid, SizeOf(Grid), 0);
end;

function TForm1.DropDiscImmediate(Col: Integer; out RowPlaced: Integer)
  : Boolean;
var
  R: Integer;
begin
  Result := False;
  RowPlaced := -1;
  if (Col < 0) or (Col > 6) then
    Exit;
  for R := 5 downto 0 do
  begin
    if Grid[R, Col] = 0 then
    begin
      Grid[R, Col] := CurrentPlayer;
      RowPlaced := R;
      Result := True;
      Exit;
    end;
  end;
end;

function TForm1.CanDropInColumn(const AGrid: TGridArray; Col: Integer;
  out RowPlaced: Integer): Boolean;
var
  R: Integer;
begin
  Result := False;
  RowPlaced := -1;
  if (Col < 0) or (Col > 6) then
    Exit;
  for R := 5 downto 0 do
  begin
    if AGrid[R, Col] = 0 then
    begin
      RowPlaced := R;
      Result := True;
      Exit;
    end;
  end;
end;

function TForm1.CheckWinGrid(const AGrid: TGridArray;
  Row, Col: Integer): Boolean;
  function CountDirLocal(dr, dc: Integer): Integer;
  var
    R, c, cnt: Integer;
  begin
    cnt := 0;
    R := Row + dr;
    c := Col + dc;
    while (R >= 0) and (R <= 5) and (c >= 0) and (c <= 6) and
      (AGrid[R, c] = AGrid[Row, Col]) do
    begin
      Inc(cnt);
      R := R + dr;
      c := c + dc;
    end;
    Result := cnt;
  end;

var
  total: Integer;
begin
  if (Row < 0) or (Col < 0) then
    Exit(False);
  total := 1 + CountDirLocal(0, -1) + CountDirLocal(0, 1);
  if total >= 4 then
    Exit(True);
  total := 1 + CountDirLocal(-1, 0) + CountDirLocal(1, 0);
  if total >= 4 then
    Exit(True);
  total := 1 + CountDirLocal(-1, -1) + CountDirLocal(1, 1);
  if total >= 4 then
    Exit(True);
  total := 1 + CountDirLocal(1, -1) + CountDirLocal(-1, 1);
  if total >= 4 then
    Exit(True);
  Result := False;
end;

function TForm1.CheckWin(Row, Col: Integer): Boolean;
begin
  Result := CheckWinGrid(Grid, Row, Col);
end;

procedure TForm1.ShowWinAndReset(Winner: Integer);
begin
  if Winner = 1 then
    ShowMessage('Le joueur Rouge gagne !')
  else if Winner = 2 then
    ShowMessage('Le joueur Jaune gagne !')
  else
    ShowMessage('Match nul.');

  InitGrid;
  CurrentPlayer := 1;
  PaintBox1.Invalidate;
end;

{ ---------- Animation / chute du jeton ---------- }

procedure TForm1.StartDropAnimation(Col, Row, Color: Integer);
begin
  if Animating then
    Exit;
  Animating := True;
  AnimCol := Col;
  AnimRowTarget := Row;
  AnimColor := Color;
  AnimY := -(PaintBox1.ClientHeight div 4);
  Timer1.Enabled := True;
end;

procedure TForm1.FinishDropAnimation;
var
  Winner: Boolean;
  full: Boolean;
  c: Integer;
begin
  if (AnimCol >= 0) and (AnimCol <= 6) and (AnimRowTarget >= 0) and
    (AnimRowTarget <= 5) then
    Grid[AnimRowTarget, AnimCol] := AnimColor;

  Animating := False;
  Timer1.Enabled := False;
  PaintBox1.Invalidate;

  Winner := CheckWin(AnimRowTarget, AnimCol);
  if Winner then
  begin
    ShowWinAndReset(AnimColor);
    Exit;
  end;

  full := True;
  for c := 0 to 6 do
    if Grid[0, c] = 0 then
    begin
      full := False;
      Break;
    end;
  if full then
  begin
    ShowWinAndReset(0);
    Exit;
  end;

  if AnimColor = 1 then
  begin
    CurrentPlayer := 2;
    BotTimer.Enabled := True;
  end
  else
    CurrentPlayer := 1;
end;

procedure TForm1.Timer1Timer(Sender: TObject);
var
  cellH: Integer;
  targetY: Single;
  rows: Integer;
begin
  if not Animating then
  begin
    Timer1.Enabled := False;
    Exit;
  end;

  rows := 6;
  cellH := PaintBox1.ClientHeight div rows;
  targetY := (AnimRowTarget * cellH) + (cellH / 2);

  if AnimY < targetY then
  begin
    AnimY := AnimY + AnimSpeed;
    if AnimY > targetY then
      AnimY := targetY;
    PaintBox1.Invalidate;
  end;

  if AnimY >= targetY then
    FinishDropAnimation;
end;

{ ---------- Bot (IA simple) ---------- }

function TForm1.BotChooseColumn: Integer;
var
  c, tryRow: Integer;
  tempGrid: TGridArray;
  order: array [0 .. 6] of Integer;
  i, bestIdx: Integer;
  validCols: array of Integer;
  vcCount: Integer;
begin
  for c := 0 to 6 do
  begin
    tempGrid := Grid;
    if CanDropInColumn(tempGrid, c, tryRow) then
    begin
      tempGrid[tryRow, c] := 2;
      if CheckWinGrid(tempGrid, tryRow, c) then
      begin
        Result := c;
        Exit;
      end;
    end;
  end;

  for c := 0 to 6 do
  begin
    tempGrid := Grid;
    if CanDropInColumn(tempGrid, c, tryRow) then
    begin
      tempGrid[tryRow, c] := 1;
      if CheckWinGrid(tempGrid, tryRow, c) then
      begin
        Result := c;
        Exit;
      end;
    end;
  end;

  order[0] := 3;
  order[1] := 2;
  order[2] := 4;
  order[3] := 1;
  order[4] := 5;
  order[5] := 0;
  order[6] := 6;
  bestIdx := -1;
  for i := 0 to 6 do
  begin
    c := order[i];
    if Grid[0, c] = 0 then
    begin
      if (bestIdx = -1) and (Random < 0.7) then
      begin
        Result := c;
        Exit;
      end;
      if bestIdx = -1 then
        bestIdx := c;
    end;
  end;

  if bestIdx <> -1 then
  begin
    Result := bestIdx;
    Exit;
  end;

  vcCount := 0;
  SetLength(validCols, 0);
  for c := 0 to 6 do
    if Grid[0, c] = 0 then
    begin
      Inc(vcCount);
      SetLength(validCols, vcCount);
      validCols[vcCount - 1] := c;
    end;

  if vcCount > 0 then
    Result := validCols[Random(vcCount)]
  else
    Result := 3;
end;

procedure TForm1.BotTimerHandler(Sender: TObject);
var
  botCol: Integer;
  botRow: Integer;
begin
  BotTimer.Enabled := False;
  botCol := BotChooseColumn;
  botRow := -1;
  if CanDropInColumn(Grid, botCol, botRow) then
    StartDropAnimation(botCol, botRow, 2)
  else
    CurrentPlayer := 1;
end;

{ ---------- Graphisme (sans ombres, sans bouton) ---------- }

procedure TForm1.DrawBoard(G: TGPGraphics; const R: TRect);
var
  rows, cols: Integer;
  cellW, cellH: Integer;
  i, j: Integer;
  boardRect: TGPRectF;
  penGrid: TGPPen;
  brushHole: TGPSolidBrush;
  radius, cx, cy: Single;
  gdiRect: TGPRectF;
  gradBrush: TGPLinearGradientBrush;
  hoverRect: TGPRectF;
  outerColor, innerColor: TGPColor;
  smallRect: TGPRectF;
  animRect: TGPRectF;
  animCx, animCy: Single;
  animColorBrush: TGPSolidBrush;
begin
  rows := 6;
  cols := 7;
  G.SetSmoothingMode(SmoothingModeAntiAlias);

  boardRect.X := R.Left;
  boardRect.Y := R.Top;
  boardRect.Width := R.Right - R.Left;
  boardRect.Height := R.Bottom - R.Top;

  gradBrush := TGPLinearGradientBrush.Create(MakePoint(R.Left, R.Top),
    MakePoint(R.Right, R.Bottom), MakeColor(255, 12, 24, 40),
    MakeColor(255, 18, 36, 60));
  try
    G.FillRectangle(gradBrush, boardRect);
  finally
    gradBrush.Free;
  end;

  cellW := (R.Right - R.Left) div cols;
  cellH := (R.Bottom - R.Top) div rows;
  radius := Min(cellW, cellH) * 0.42;

  penGrid := TGPPen.Create(MakeColor(200, 0, 0, 0), 1.0);
  try
    penGrid.SetLineJoin(LineJoinRound);

    brushHole := TGPSolidBrush.Create(MakeColor(255, 14, 20, 36));
    try
      if (HoverCol >= 0) and (HoverCol <= 6) then
      begin
        hoverRect.X := R.Left + HoverCol * cellW;
        hoverRect.Y := R.Top;
        hoverRect.Width := cellW;
        hoverRect.Height := R.Bottom - R.Top;
        G.FillRectangle(TGPSolidBrush.Create(MakeColor(12, 255, 255, 255)),
          hoverRect);
      end;

      for i := 0 to rows - 1 do
      begin
        for j := 0 to cols - 1 do
        begin
          cx := R.Left + j * cellW + (cellW / 2);
          cy := R.Top + i * cellH + (cellH / 2);

          // trou
          gdiRect.X := cx - radius;
          gdiRect.Y := cy - radius;
          gdiRect.Width := radius * 2;
          gdiRect.Height := radius * 2;
          G.FillEllipse(brushHole, gdiRect);

          if Grid[i, j] = 1 then
          begin
            outerColor := MakeColor(255, 200, 40, 60);
            innerColor := MakeColor(255, 255, 120, 130);
            G.FillEllipse(TGPSolidBrush.Create(outerColor), gdiRect);
            smallRect := gdiRect;
            smallRect.X := smallRect.X + radius * 0.18;
            smallRect.Y := smallRect.Y + radius * 0.18;
            smallRect.Width := smallRect.Width - radius * 0.36;
            smallRect.Height := smallRect.Height - radius * 0.36;
            G.FillEllipse(TGPSolidBrush.Create(innerColor), smallRect);
            G.DrawEllipse(penGrid, gdiRect);
          end
          else if Grid[i, j] = 2 then
          begin
            outerColor := MakeColor(255, 230, 190, 40);
            innerColor := MakeColor(255, 255, 245, 140);
            G.FillEllipse(TGPSolidBrush.Create(outerColor), gdiRect);
            smallRect := gdiRect;
            smallRect.X := smallRect.X + radius * 0.18;
            smallRect.Y := smallRect.Y + radius * 0.18;
            smallRect.Width := smallRect.Width - radius * 0.36;
            smallRect.Height := smallRect.Height - radius * 0.36;
            G.FillEllipse(TGPSolidBrush.Create(innerColor), smallRect);
            G.DrawEllipse(penGrid, gdiRect);
          end
          else
            G.DrawEllipse(penGrid, gdiRect);
        end;
      end;

      if Animating then
      begin
        animCx := R.Left + AnimCol * cellW + (cellW / 2);
        animCy := AnimY;
        animRect.X := animCx - radius;
        animRect.Y := animCy - radius;
        animRect.Width := radius * 2;
        animRect.Height := radius * 2;

        if AnimColor = 1 then
          animColorBrush := TGPSolidBrush.Create(MakeColor(255, 200, 40, 60))
        else
          animColorBrush := TGPSolidBrush.Create(MakeColor(255, 230, 190, 40));
        try
          G.FillEllipse(animColorBrush, animRect);
          G.DrawEllipse(penGrid, animRect);
        finally
          animColorBrush.Free;
        end;
      end;

    finally
      brushHole.Free;
    end;
  finally
    penGrid.Free;
  end;
end;

procedure TForm1.PaintBox1Paint(Sender: TObject);
var
  G: TGPGraphics;
  R: TRect;
begin
  R := PaintBox1.ClientRect;
  G := TGPGraphics.Create(PaintBox1.Canvas.Handle);
  try
    DrawBoard(G, R);
  finally
    G.Free;
  end;
end;

{ ---------- Interaction utilisateur ---------- }

procedure TForm1.PaintBox1MouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  Col: Integer;
begin
  Col := X div (Max(1, PaintBox1.Width div 7));
  if Col < 0 then
    Col := 0;
  if Col > 6 then
    Col := 6;
  if Col <> HoverCol then
  begin
    HoverCol := Col;
    PaintBox1.Invalidate;
  end;
end;

procedure TForm1.PaintBox1MouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  colClicked, cellW: Integer;
  RowPlaced: Integer;
begin
  if Button <> mbLeft then
    Exit;
  if Animating then
    Exit;

  cellW := PaintBox1.Width div 7;
  if cellW = 0 then
    Exit;
  colClicked := X div cellW;
  if colClicked < 0 then
    colClicked := 0;
  if colClicked > 6 then
    colClicked := 6;

  if Grid[0, colClicked] <> 0 then
    Exit;

  if DropDiscImmediate(colClicked, RowPlaced) then
  begin
    Grid[RowPlaced, colClicked] := 0;
    StartDropAnimation(colClicked, RowPlaced, 1);
  end;
end;

procedure TForm1.FormResize(Sender: TObject);
begin
  PaintBox1.Invalidate;
end;

end.
