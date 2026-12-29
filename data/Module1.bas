Attribute VB_Name = "Module1"
Option Explicit
' 3チームのWBS(シンプルガントチャート)を読み込み、同じフェーズを1つにまとめて
' マスタWBSに反映する。どのチームのタスクかは「チーム」列に入れる。
' 取り込んだ行にはA列に白文字で「取込」と印を付け、次回の取込で入れ替える。
' 印のない行(マスタだけの行)は残す。

Private Const END_TEXT As String = "この行の上に新しい行を挿入"
Private Const FIRST_ROW As Long = 8      ' 7行目は数式保持用の非表示行
Private Const MAX_ROW As Long = 2000
Private Const TEAMS As Long = 3
Private Const MASTER_ONLY As Long = 4
Private Const COL_TEAM As Long = 3       ' マスタだけにある「チーム」列
Private Const COL_DAYS As Long = 9       ' マスタの「日数」列(非表示)
Private Const TAG As String = "取込"
Private Const TTL As String = "チームWBS取込"

' 読み込んだ行: 1=P(フェーズ)/T(タスク) 2=チーム 3=フェーズの照合キー 4=行の高さ
' 40=マスタだけの行のチーム欄
' 5から39はタスク・担当者・進捗状況・開始・終了の順に、1列につき7項目(値・表示形式・塗り・太字・文字色・横位置・字下げ)
Private mD() As Variant
Private mCnt As Long
' まとめたフェーズ(並び順): 見出しの行番号(mD)・照合キー・番号
Private mPh() As Long
Private mKey() As String
Private mNum() As Double
Private mPhCnt As Long
Private mWarn As String

' 読み込むファイル名(変えるときはここを直す)
Private Function TeamFile(ByVal i As Long) As String
    Select Case i
        Case 1: TeamFile = "WBS_アプリ.xlsx"
        Case 2: TeamFile = "WBS_API.xlsx"
        Case 3: TeamFile = "WBS_基盤.xlsx"
    End Select
End Function

' マスタの「チーム」列に入れる名前
Private Function TeamName(ByVal i As Long) As String
    Select Case i
        Case 1: TeamName = "アプリ"
        Case 2: TeamName = "API"
        Case 3: TeamName = "基盤"
    End Select
End Function

' ボタンから呼ばれる入口
Public Sub ImportTeamWBS()
    Dim p(1 To 3) As String, i As Long
    For i = 1 To TEAMS
        p(i) = ResolvePath(TeamFile(i))
        If p(i) = "" Then
            MsgBox TeamFile(i) & " が選ばれなかったため、取込をやめました。何も変更していません。" & vbLf & _
                   "フェーズをまとめるため、3チーム分のファイルがそろっている必要があります。", vbInformation, TTL
            Exit Sub
        End If
    Next i
    MsgBox RunImport(p(1), p(2), p(3), False), vbInformation, TTL
End Sub

' 取込の本体。silent=True のときは確認画面を出さない
Public Function RunImport(ByVal path1 As String, ByVal path2 As String, ByVal path3 As String, ByVal silent As Boolean) As String
    Dim ws As Object, wb As Object, s As Object, a As Long, b As Long, i As Long, j As Long
    Dim p(1 To 3) As String, books(1 To 3) As Object
    Dim r1 As Long, cur As Long, extra As Long, info As String, msg As String, writing As Boolean

    Set ws = ThisWorkbook.Worksheets(1)
    p(1) = path1: p(2) = path2: p(3) = path3
    For i = 1 To TEAMS
        If p(i) = "" Then
            RunImport = "3チーム分のファイルがそろっていません。何も変更していません。"
            Exit Function
        End If
        For j = i + 1 To TEAMS
            If LCase(p(i)) = LCase(p(j)) Then
                RunImport = TeamName(i) & "と" & TeamName(j) & "に同じファイルが指定されています。何も変更していません。"
                Exit Function
            End If
        Next j
    Next i
    If Txt(ws.Cells(6, COL_TEAM).Value) <> "チーム" Then
        RunImport = "マスタのC列に「チーム」列がありません。チーム列のあるマスタWBSを使ってください。何も変更していません。"
        Exit Function
    End If
    mCnt = 0: mPhCnt = 0: mWarn = ""
    ReDim mD(1 To 40, 1 To 1)
    ReDim mPh(1 To 1)
    ReDim mKey(1 To 1)
    ReDim mNum(1 To 1)

    On Error GoTo Fail
    Application.ScreenUpdating = False
    ' すべて読み終えてから、マスタに書き込む
    For i = 1 To TEAMS
        Set wb = Nothing
        Set s = Nothing
        msg = OpenTeam(p(i), wb, s, a, b)
        Set books(i) = wb
        If msg = "" Then msg = ReadTeam(s, i, a, b, info)
        If msg <> "" Then GoTo Finish
    Next i
    extra = ReadMasterOnly(ws, r1, cur)
    If Not silent Then
        Application.ScreenUpdating = True
        msg = "3チームのWBSをフェーズごとにまとめて、マスタに反映します。" & vbLf & vbLf & info
        If extra > 0 Then msg = msg & "マスタだけの行: " & extra & "行(残します)" & vbLf
        msg = msg & vbLf & "まとめた後のフェーズ: " & mPhCnt & "個" & vbLf & PhaseList()
        If mWarn <> "" Then msg = msg & vbLf & "【確認】" & vbLf & Left(mWarn, 300)
        If MsgBox(Left(msg, 960) & vbLf & "反映しますか?", vbYesNo + vbQuestion, TTL) <> vbYes Then
            msg = "取り消しました。マスタWBSは変更していません。"
            GoTo Finish
        End If
        Application.ScreenUpdating = False
    End If
    writing = True
    WriteMaster ws, r1, cur
    msg = "取込が終わりました。" & vbLf & "フェーズ " & mPhCnt & "個 / タスク " & CountTasks() & "件"
    If mWarn <> "" Then msg = msg & vbLf & vbLf & "【確認】" & vbLf & Left(mWarn, 600)
Finish:
    On Error Resume Next    ' 後始末は最後まで行う
    For i = 1 To TEAMS
        CloseBook books(i)
    Next i
    Application.EnableEvents = True
    Application.ScreenUpdating = True
    RunImport = msg
    Exit Function
Fail:
    msg = "エラーで中断しました: " & Err.Description
    If writing Then msg = msg & vbLf & "マスタが途中まで変わっている可能性があります。保存せずに閉じるか、SharePointのバージョン履歴で取込前に戻してください。"
    CloseBook wb
    Resume Finish
End Function

' マスタと同じフォルダ(SharePointを含む)にあればそのファイル、なければ選択画面
Private Function ResolvePath(ByVal fn As String) As String
    Dim p As String, v As Variant
    p = ThisWorkbook.Path
    If LCase(Left(p, 4)) = "http" Then
        p = p & "/" & fn
        If UrlOpens(p, fn) Then ResolvePath = p: Exit Function
    ElseIf p <> "" Then
        p = p & Application.PathSeparator & fn
        If FileExists(p) Then ResolvePath = p: Exit Function
    End If
    v = Application.GetOpenFilename("Excelファイル (*.xlsx;*.xlsm),*.xlsx;*.xlsm", , fn & " を選んでください(キャンセル = 取込をやめる)")
    If VarType(v) = vbString Then ResolvePath = CStr(v)
End Function

' SharePoint上のファイルはDirで調べられないため、開けるかどうかで確かめる
Private Function UrlOpens(ByVal p As String, ByVal fn As String) As Boolean
    Dim w As Object, wb As Object
    For Each w In Workbooks
        ' 開いているファイルは閉じずに、後の確認でお知らせする
        If LCase(w.Name) = LCase(fn) Then UrlOpens = True: Exit Function
    Next w
    On Error Resume Next
    Application.ScreenUpdating = False
    Application.DisplayAlerts = False
    Application.EnableEvents = False
    Set wb = Workbooks.Open(p, 0, True)
    If Not wb Is Nothing Then
        UrlOpens = True
        wb.Close False
    End If
    Application.EnableEvents = True
    Application.DisplayAlerts = True
    Application.ScreenUpdating = True
End Function

' ファイルが最後に保存された日時(差し替え忘れの確認用)
Private Function SavedAt(ByVal s As Object) As String
    Dim v As Variant
    SavedAt = "不明"
    On Error Resume Next
    v = s.Parent.BuiltinDocumentProperties("Last Save Time").Value
    If IsDate(v) Then SavedAt = Format(v, "yyyy/mm/dd hh:nn")
End Function

Private Function FileExists(ByVal p As String) As Boolean
    On Error Resume Next
    FileExists = (Dir(p) <> "")
End Function

Private Function FileName(ByVal p As String) As String
    p = Replace(p, "/", "\")
    FileName = Mid(p, InStrRev(p, "\") + 1)
End Function

' ファイルを読み取り専用で開き、タスクの範囲を返す。問題があれば文章を返す
Private Function OpenTeam(ByVal path As String, ByRef wb As Object, ByRef s As Object, ByRef a As Long, ByRef b As Long) As String
    Dim w As Object, fn As String
    fn = FileName(path)
    For Each w In Workbooks
        If LCase(w.Name) = LCase(fn) Then
            OpenTeam = fn & " が開いています。閉じてからやり直してください。何も変更していません。"
            Exit Function
        End If
    Next w
    Application.EnableEvents = False
    Set wb = Workbooks.Open(path, 0, True)
    Application.EnableEvents = True
    Set s = wb.Worksheets(1)
    If Txt(s.Cells(6, 2).Value) <> "タスク" Or Txt(s.Cells(6, 3).Value) <> "担当者" Or Txt(s.Cells(6, 4).Value) <> "進捗状況" _
       Or Txt(s.Cells(6, 5).Value) <> "開始" Or Txt(s.Cells(6, 6).Value) <> "終了" Then
        OpenTeam = fn & " の見出し(B6からF6)が、テンプレートの「タスク・担当者・進捗状況・開始・終了」と違います。何も変更していません。"
        Exit Function
    End If
    a = FIRST_ROW
    b = EndRow(s) - 1
    ' 末尾の空行は除く
    Do While b >= a
        If RowHasData(s, b) Then Exit Do
        b = b - 1
    Loop
    If b < a Then
        OpenTeam = fn & " にタスクがありません。何も変更していません。"
        Exit Function
    End If
End Function

' 1チーム分を読み、フェーズとタスクに分ける。問題があれば文章を返す
Private Function ReadTeam(ByVal s As Object, ByVal team As Long, ByVal a As Long, ByVal b As Long, ByRef info As String) As String
    Dim r As Long, key As String, nP As Long, nT As Long
    For r = a To b
        If RowHasData(s, r) Then
            If IsPhase(s, r) Then
                key = AddPhase(s, r, team, key)
                nP = nP + 1
            ElseIf key = "" Then
                ReadTeam = TeamFile(team) & " の" & r & "行目「" & Left(Txt(s.Cells(r, 2).Value), 30) & "」が、どのフェーズにも入っていません。" & vbLf & _
                           "フェーズの見出しは、テンプレートと同じ太字にしてください。何も変更していません。"
                Exit Function
            Else
                AddRow s, r, "T", team, key
                nT = nT + 1
            End If
        End If
    Next r
    info = info & TeamName(team) & ": フェーズ" & nP & " / タスク" & nT & "(最終保存 " & SavedAt(s) & ")" & vbLf
End Function

' マスタから、前回取り込んだ範囲と、その中にあるマスタだけの行を読む
Private Function ReadMasterOnly(ByVal ws As Object, ByRef r1 As Long, ByRef cur As Long) As Long
    Dim e As Long, r As Long, last As Long, key As String, headRow As Long, headKey As String, n As Long
    e = EndRow(ws)
    r1 = 0
    For r = FIRST_ROW To e - 1
        If Txt(ws.Cells(r, 1).Value) = TAG Then r1 = r: Exit For
    Next r
    If r1 = 0 Then
        ' 初回は、最終行の手前の空行から書く
        r1 = e
        Do While r1 > FIRST_ROW
            If RowHasData(ws, r1 - 1) Then Exit Do
            r1 = r1 - 1
        Loop
        cur = 0
        Exit Function
    End If
    last = r1
    For r = r1 To e - 1
        If RowHasData(ws, r) Then
            last = r
            If IsPhase(ws, r) Then
                headKey = PhaseKey(Txt(ws.Cells(r, 2).Value))
                headRow = r
                If Txt(ws.Cells(r, 1).Value) <> TAG Then
                    key = AddPhase(ws, r, MASTER_ONLY, key)
                    n = n + 1
                ElseIf FindPhase(headKey) > 0 Then
                    key = headKey
                End If
            ElseIf Txt(ws.Cells(r, 1).Value) <> TAG Then
                ' チーム側から消えたフェーズの下にある場合は、見出しごと残す
                If headRow > 0 Then
                    If FindPhase(headKey) = 0 Then key = AddPhase(ws, headRow, MASTER_ONLY, key)
                End If
                AddRow ws, r, "T", MASTER_ONLY, headKey
                n = n + 1
            End If
        End If
    Next r
    cur = last - r1 + 1
    ReadMasterOnly = n
End Function

' 見出し行かどうか(テンプレートのフェーズ行は太字)
Private Function IsPhase(ByVal s As Object, ByVal r As Long) As Boolean
    Dim v As Variant
    If Txt(s.Cells(r, 2).Value) = "" Then Exit Function
    v = s.Cells(r, 2).Font.Bold
    If IsNull(v) Then IsPhase = True Else IsPhase = CBool(v)
End Function

' フェーズを追加し、照合キーを返す。同じフェーズがあればまとめる
Private Function AddPhase(ByVal s As Object, ByVal r As Long, ByVal team As Long, ByVal prevKey As String) As String
    Dim t As String, key As String, n As Double, f As Long, pos As Long, i As Long, t0 As String
    t = Txt(s.Cells(r, 2).Value)
    key = PhaseKey(t)
    AddPhase = key
    f = FindPhase(key)
    If f > 0 Then
        t0 = CStr(mD(5, mPh(f)))
        If Norm(t0) <> Norm(t) And team <= TEAMS Then mWarn = mWarn & TeamName(team) & "の「" & Left(t, 25) & "」は「" & Left(t0, 25) & "」にまとめました" & vbLf
        Exit Function
    End If
    AddRow s, r, "P", team, key
    ' 番号があれば番号順、なければ同じファイルで直前にあるフェーズの次に置く
    n = PhaseNum(t)
    pos = mPhCnt + 1
    If n >= 0 Then
        For i = mPhCnt To 1 Step -1
            If mNum(i) > n Then pos = i
        Next i
        ' 番号のない「リリース」などより前に入るよう、小さい番号の直後に置く
        For i = 1 To mPhCnt
            If mNum(i) >= 0 And mNum(i) <= n Then pos = i + 1
        Next i
    ElseIf prevKey <> "" Then
        If FindPhase(prevKey) > 0 Then pos = FindPhase(prevKey) + 1
    End If
    mPhCnt = mPhCnt + 1
    ReDim Preserve mPh(1 To mPhCnt)
    ReDim Preserve mKey(1 To mPhCnt)
    ReDim Preserve mNum(1 To mPhCnt)
    For i = mPhCnt To pos + 1 Step -1
        mPh(i) = mPh(i - 1): mKey(i) = mKey(i - 1): mNum(i) = mNum(i - 1)
    Next i
    mPh(pos) = mCnt: mKey(pos) = key: mNum(pos) = n
End Function

Private Function FindPhase(ByVal key As String) As Long
    Dim i As Long
    For i = 1 To mPhCnt
        If mKey(i) = key Then FindPhase = i: Exit Function
    Next i
End Function

' 「フェーズ1 ○○」は番号で、それ以外は名前全体で照合する
Private Function PhaseKey(ByVal t As String) As String
    Dim s As String, d As String, nx As String
    s = Norm(t)
    d = LeadDigits(s)
    PhaseKey = s
    If d = "" Then Exit Function
    nx = Mid(s, Len(PhaseWord(s)) + Len(d) + 1, 1)
    ' 1-1 や 1.5 のような枝番は別のフェーズとして扱う
    If nx <> "" And InStr("-._", nx) > 0 Then
        If Mid(s, Len(PhaseWord(s)) + Len(d) + 2, 1) Like "[0-9]" Then Exit Function
    End If
    PhaseKey = "フェーズ#" & CStr(CDbl(d))
End Function

Private Function PhaseNum(ByVal t As String) As Double
    Dim d As String
    d = LeadDigits(Norm(t))
    If d = "" Then PhaseNum = -1 Else PhaseNum = CDbl(d)
End Function

Private Function PhaseWord(ByVal s As String) As String
    If Left(s, 4) = "フェーズ" Then PhaseWord = "フェーズ"
    If Left(s, 5) = "PHASE" Then PhaseWord = "PHASE"
End Function

Private Function LeadDigits(ByVal s As String) As String
    Dim i As Long, w As String
    w = PhaseWord(s)
    If w = "" Then Exit Function
    For i = Len(w) + 1 To Len(s)
        If Mid(s, i, 1) < "0" Or Mid(s, i, 1) > "9" Or Len(LeadDigits) > 6 Then Exit For
        LeadDigits = LeadDigits & Mid(s, i, 1)
    Next i
End Function

' 空白・全角半角・大文字小文字の違いをそろえる
Private Function Norm(ByVal t As String) As String
    Dim i As Long, c As Long, o As String
    For i = 1 To Len(t)
        c = AscW(Mid(t, i, 1))
        If c < 0 Then c = c + 65536
        If c >= 65281 And c <= 65374 Then c = c - 65248
        If c <> 32 And c <> 12288 And c <> 160 And c <> 9 And c <> 10 And c <> 13 Then
            If c < 128 Then o = o & UCase(Chr(c)) Else o = o & Mid(t, i, 1)
        End If
    Next i
    Norm = o
End Function

' 1行分の値と見た目を控える
Private Sub AddRow(ByVal s As Object, ByVal r As Long, ByVal kind As String, ByVal team As Long, ByVal key As String)
    Dim k As Long, o As Long, c As Object, v As Variant
    mCnt = mCnt + 1
    ReDim Preserve mD(1 To 40, 1 To mCnt)
    mD(1, mCnt) = kind: mD(2, mCnt) = team: mD(3, mCnt) = key: mD(4, mCnt) = s.Rows(r).RowHeight
    For k = 2 To 6
        o = 5 + (k - 2) * 7
        Set c = s.Cells(r, ColOf(s, k))
        v = c.Value
        If IsError(v) Then
            mWarn = mWarn & "「" & Left(Txt(s.Cells(r, 2).Value), 25) & "」の" & Txt(s.Cells(6, ColOf(s, k)).Value) & "がエラー値のため、空欄にしました" & vbLf
            v = Empty
        ElseIf Txt(v) = "" Then
            v = Empty
        End If
        mD(o, mCnt) = v
        mD(o + 1, mCnt) = c.NumberFormat
        mD(o + 2, mCnt) = c.Interior.Color
        mD(o + 3, mCnt) = c.Font.Bold
        mD(o + 4, mCnt) = c.Font.Color
        mD(o + 5, mCnt) = c.HorizontalAlignment
        mD(o + 6, mCnt) = c.IndentLevel
    Next k
    If team = MASTER_ONLY Then mD(40, mCnt) = Txt(s.Cells(r, COL_TEAM).Value)
End Sub

' テンプレートの列番号(2から6)を、シートの実際の列番号に直す。マスタはチーム列の分だけ右にずれる
Private Function ColOf(ByVal s As Object, ByVal k As Long) As Long
    ColOf = k
    If k >= COL_TEAM Then
        If Txt(s.Cells(6, COL_TEAM).Value) = "チーム" Then ColOf = k + 1
    End If
End Function

Private Function CountTasks() As Long
    Dim i As Long
    For i = 1 To mCnt
        If mD(1, i) = "T" Then CountTasks = CountTasks + 1
    Next i
End Function

Private Function PhaseList() As String
    Dim i As Long
    For i = 1 To mPhCnt
        If i <= 10 Then PhaseList = PhaseList & "　" & Left(CStr(mD(5, mPh(i))), 25) & vbLf
    Next i
    If mPhCnt > 10 Then PhaseList = PhaseList & "　ほか" & (mPhCnt - 10) & "個" & vbLf
End Function

' まとめた内容をマスタに書く。r1=書き始める行、cur=前回の行数(0は初回)
Private Sub WriteMaster(ByVal ws As Object, ByVal r1 As Long, ByVal cur As Long)
    Dim n As Long, i As Long, h As Long, t As Long, r As Long, first As Long
    ClearFilter ws
    n = mCnt
    If cur = 0 Then
        ' 空行を1行残して増やす
        For i = 1 To n
            If RowHasData(ws, r1) Then ws.Rows(r1).Insert Else ws.Rows(r1 + 1).Insert
        Next i
    Else
        For i = cur + 1 To n
            ws.Rows(r1 + i - 1).Insert
        Next i
        For i = cur To n + 1 Step -1
            ws.Rows(r1 + i - 1).Delete
        Next i
    End If
    r = r1
    For h = 1 To mPhCnt
        PutRow ws, r, mPh(h), 0
        r = r + 1
        first = 0
        ' チーム順(アプリ・API・基盤・マスタだけの行)に並べる
        For t = 1 To MASTER_ONLY
            For i = 1 To mCnt
                If mD(1, i) = "T" And mD(2, i) = t And mD(3, i) = mKey(h) Then
                    If first = 0 Then first = i
                    PutRow ws, r, i, first
                    r = r + 1
                End If
            Next i
        Next t
    Next h
End Sub

' チームなどで絞り込み中なら解除する
Private Sub ClearFilter(ByVal ws As Object)
    On Error Resume Next
    If ws.FilterMode Then ws.ShowAllData
End Sub

' 1行書く。colorOf>0 のときは、同じフェーズの最初のタスクと同じ塗りにそろえる
Private Sub PutRow(ByVal ws As Object, ByVal r As Long, ByVal i As Long, ByVal colorOf As Long)
    Dim k As Long, o As Long, v As Variant, c As Object
    If colorOf = 0 Then colorOf = i
    ws.Rows(r).Hidden = False
    ws.Rows(r).RowHeight = mD(4, i)
    For k = 2 To 6
        o = 5 + (k - 2) * 7
        Set c = ws.Cells(r, ColOf(ws, k))
        v = mD(o, i)
        ' フェーズ行はチームごとに値が違いうるため、名前だけにする
        If mD(1, i) = "P" And k > 2 And mD(2, i) <= TEAMS Then v = Empty
        Look c, mD(o + 1, i), mD(o + 2, colorOf), mD(o + 3, i), mD(o + 4, i), mD(o + 5, i), mD(o + 6, i)
        If IsEmpty(v) Then
            c.ClearContents
        ElseIf VarType(v) = vbString Then
            c.Value = Safe(CStr(v))
        Else
            ' 数式は持ち込まず値だけにする(別ファイルへのリンクを残さない)
            c.Value = CDbl(v)
            c.NumberFormat = mD(o + 1, i)
        End If
    Next k
    ' チーム列(見た目は担当者列にそろえる)
    Set c = ws.Cells(r, COL_TEAM)
    Look c, "@", mD(14, colorOf), mD(15, i), mD(16, i), mD(17, i), mD(18, i)
    If mD(1, i) = "T" And mD(2, i) <= TEAMS Then
        c.Value = TeamName(mD(2, i))
    ElseIf mD(2, i) = MASTER_ONLY And Txt(mD(40, i)) <> "" Then
        c.Value = Safe(CStr(mD(40, i)))
    Else
        c.ClearContents
    End If
    ws.Cells(r, COL_DAYS).Formula = ws.Cells(7, COL_DAYS).Formula
    If mD(2, i) <= TEAMS Then
        ws.Cells(r, 1).Value = TAG
        ws.Cells(r, 1).Font.Color = RGB(255, 255, 255)
    Else
        ws.Cells(r, 1).ClearContents
    End If
End Sub

Private Sub Look(ByVal c As Object, ByVal nf As Variant, ByVal fillC As Variant, ByVal bold As Variant, ByVal fontC As Variant, ByVal al As Variant, ByVal ind As Variant)
    On Error Resume Next
    c.NumberFormat = nf
    c.Interior.Color = fillC
    c.Font.Bold = bold
    c.Font.Color = fontC
    c.HorizontalAlignment = al
    c.IndentLevel = ind
End Sub

Private Sub CloseBook(ByVal wb As Object)
    If Not wb Is Nothing Then wb.Close False
End Sub

Private Function RowHasData(ByVal ws As Object, ByVal r As Long) As Boolean
    Dim k As Long
    For k = 2 To ColOf(ws, 6)
        If Txt(ws.Cells(r, k).Value) <> "" Then RowHasData = True: Exit Function
    Next k
End Function

' 「この行の上に新しい行を挿入する」の行。なければ最後のデータの次の行
Private Function EndRow(ByVal ws As Object) As Long
    Dim d As Variant, r As Long, k As Long, last As Long, lc As Long
    lc = ColOf(ws, 6)
    d = ws.Range(ws.Cells(1, 1), ws.Cells(MAX_ROW, lc)).Value
    last = FIRST_ROW - 1
    For r = FIRST_ROW To MAX_ROW
        If Left(Txt(d(r, 2)), Len(END_TEXT)) = END_TEXT Then EndRow = r: Exit Function
        For k = 2 To lc
            If Txt(d(r, k)) <> "" Then last = r
        Next k
    Next r
    EndRow = last + 1
End Function

Private Function Txt(ByVal v As Variant) As String
    If IsError(v) Then Exit Function
    If IsNull(v) Or IsEmpty(v) Then Exit Function
    Txt = Trim(CStr(v))
End Function

' 読み込んだ文字列が数式として動かないようにする
Private Function Safe(ByVal s As String) As String
    If s <> "" And InStr("=+-@", Left(s, 1)) > 0 Then Safe = "'" & s Else Safe = s
End Function
