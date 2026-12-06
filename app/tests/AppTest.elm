module AppTest exposing (suite)

import Domain.Helper as Helper
import Expect
import Json.Decode as Decode
import Json.Encode as Encode
import JsonConverter
import Main
import Random
import Test exposing (..)
import Type exposing (..)


-- MARK: テスト用フィクスチャ・ヘルパー


samplePage1 : Page
samplePage1 =
    { id = "p1"
    , title = "First Page"
    , content = "# First Page\nHello world"
    }


samplePage2 : Page
samplePage2 =
    { id = "p2"
    , title = "Second Page"
    , content = "# Second Page\nSecond body"
    }


sampleBook : Book
sampleBook =
    { id = "b1"
    , title = "Book 1"
    , pages = [ samplePage1 ]
    }


sampleShelf : Shelf
sampleShelf =
    { id = "s1"
    , name = "Shelf 1"
    , books = [ sampleBook ]
    }


baseModel : Model
baseModel =
    { past = []
    , present =
        { shelves = [ sampleShelf ]
        , currentShelfId = "s1"
        , currentBookId = Just "b1"
        , currentPageIndex = 0
        , currentHeading = [ "First Page" ]
        }
    , future = []
    , seed = Random.initialSeed 42
    , mainViewMode = PageView
    , mode = ViewMode
    , sidebarTab = TocTab
    , sidebarMode = NormalSidebar
    , searchText = ""
    , editing = Nothing
    , fontSize = Medium
    , colorTheme = Light
    , renderStyle = Standard
    , scrollRatio = 0
    , headingPositions = []
    , draggingState = Nothing
    , pageCreationBuffer = []
    , pageCreationTitle = ""
    , visibleHeadingLevel = H3
    , contentWidth = Normal
    , isRightSideWindowVisible = True
    , openMenuId = Nothing
    , modalAlert = Nothing
    , typingSessionBaseline = Nothing
    , editorDebounceCounter = 0
    , windowWidth = 1024
    , mobileOverlay = NoOverlay
    , touchStart = Nothing
    }


twoPageModel : Model
twoPageModel =
    let
        book2 =
            { sampleBook | pages = [ samplePage1, samplePage2 ] }

        shelf2 =
            { sampleShelf | books = [ book2 ] }

        present =
            baseModel.present
    in
    { baseModel | present = { present | shelves = [ shelf2 ] } }


run : Msg -> Model -> Model
run msg model =
    Main.update msg model |> Tuple.first


pageCount : Model -> Int
pageCount model =
    Helper.getCurrentBook model.present
        |> Maybe.map (.pages >> List.length)
        |> Maybe.withDefault 0


bookCountInCurrentShelf : Model -> Int
bookCountInCurrentShelf model =
    Helper.getCurrentShelf model.present
        |> Maybe.map (.books >> List.length)
        |> Maybe.withDefault 0



-- MARK: テストスイート


suite : Test
suite =
    describe "Pumice ファイル入出力・UNDO/REDO テスト"
        [ roundTripTests
        , jsonImportGuardTests
        , pageAndZipTests
        , undoRedoTests
        , consistencyTests
        ]



-- 1. JSON エクスポート → インポート往復テスト


roundTripTests : Test
roundTripTests =
    describe "1. JSON エクスポート → インポート往復 (JsonConverter)"
        [ test "全体バックアップ出力を decodeImportPayload で復元できる" <|
            \_ ->
                let
                    customModel =
                        { baseModel
                            | fontSize = Large
                            , colorTheme = Dark
                            , renderStyle = Academic
                            , visibleHeadingLevel = H1
                            , contentWidth = Wide
                            , sidebarMode = LeftSidebar
                            , sidebarTab = BookListTab
                            , isRightSideWindowVisible = False
                        }

                    json =
                        JsonConverter.encodeExportAll customModel
                in
                case Decode.decodeString JsonConverter.decodeImportPayload json of
                    Ok (JsonConverter.ParsedAll decoded) ->
                        Expect.all
                            [ \m -> Expect.equal customModel.present m.present
                            , \m -> Expect.equal Large m.fontSize
                            , \m -> Expect.equal Dark m.colorTheme
                            , \m -> Expect.equal Academic m.renderStyle
                            , \m -> Expect.equal H1 m.visibleHeadingLevel
                            , \m -> Expect.equal Wide m.contentWidth
                            , \m -> Expect.equal LeftSidebar m.sidebarMode
                            , \m -> Expect.equal BookListTab m.sidebarTab
                            , \m -> Expect.equal False m.isRightSideWindowVisible
                            ]
                            decoded

                    other ->
                        Expect.fail ("デコード失敗: " ++ Debug.toString other)

        , test "全体バックアップ出力を decodeAnyAllBackup で復元できる" <|
            \_ ->
                let
                    json =
                        JsonConverter.encodeExportAll baseModel
                in
                Decode.decodeString JsonConverter.decodeAnyAllBackup json
                    |> Result.map .present
                    |> Expect.equal (Ok baseModel.present)

        , test "本棚 (Shelf) の出力をそのままデコードできる" <|
            \_ ->
                let
                    json =
                        JsonConverter.encodeExportShelf sampleShelf
                in
                Decode.decodeString JsonConverter.decodeImportPayload json
                    |> Expect.equal (Ok (JsonConverter.ParsedShelf sampleShelf))

        , test "本 (Book) の出力をそのままデコードできる" <|
            \_ ->
                let
                    json =
                        JsonConverter.encodeExportBook sampleBook
                in
                Decode.decodeString JsonConverter.decodeImportPayload json
                    |> Expect.equal (Ok (JsonConverter.ParsedBook sampleBook))

        , test "旧形式バックアップ (ラッパーなしModel JSON) をデコードできる" <|
            \_ ->
                let
                    legacyJson =
                        JsonConverter.encodeModel baseModel
                in
                Decode.decodeString JsonConverter.decodeAnyAllBackup legacyJson
                    |> Result.map .present
                    |> Expect.equal (Ok baseModel.present)

        , test "旧形式 AppState (List Book) をデフォルト本棚へマイグレーションできる" <|
            \_ ->
                let
                    legacyAppStateJson =
                        Encode.list JsonConverter.encodeBook [ sampleBook ]
                            |> Encode.encode 0
                in
                case Decode.decodeString JsonConverter.decodeAppState legacyAppStateJson of
                    Ok state ->
                        Expect.all
                            [ \s -> Expect.equal "default-shelf" s.currentShelfId
                            , \s -> Expect.equal [ { id = "default-shelf", name = "Default Shelf", books = [ sampleBook ] } ] s.shelves
                            ]
                            state

                    Err err ->
                        Expect.fail (Decode.errorToString err)
        ]



-- 2. ファイル入力と場所違いガードテスト


jsonImportGuardTests : Test
jsonImportGuardTests =
    let
        shelfJson =
            JsonConverter.encodeExportShelf { id = "imp-s", name = "Imported Shelf", books = [] }

        bookJson =
            JsonConverter.encodeExportBook { id = "imp-b", title = "Imported Book", pages = [ samplePage2 ] }

        allJson =
            JsonConverter.encodeExportAll twoPageModel

        legacyAllJson =
            JsonConverter.encodeModel twoPageModel

        expectRejected target fileName jsonStr =
            let
                next =
                    run (JsonFileRead target fileName jsonStr) baseModel
            in
            Expect.all
                [ \m -> Expect.equal baseModel.present m.present
                , \m -> Expect.notEqual Nothing m.modalAlert
                ]
                next
    in
    describe "2. JSON インポートと場所違いガード"
        [ describe "正常系（正しい場所）"
            [ test "ShelfImport に 本棚JSON を入力すると末尾に追加される" <|
                \_ ->
                    let
                        next =
                            run (JsonFileRead (Just ShelfImport) "shelf.json" shelfJson) baseModel
                    in
                    Expect.all
                        [ \m -> Expect.equal Nothing m.modalAlert
                        , \m -> Expect.equal 2 (List.length m.present.shelves)
                        , \m ->
                            m.present.shelves
                                |> List.drop 1
                                |> List.head
                                |> Maybe.map .name
                                |> Expect.equal (Just "Imported Shelf")
                        ]
                        next

            , test "BookImport に 本JSON を入力すると現在の本棚の末尾に追加される" <|
                \_ ->
                    let
                        next =
                            run (JsonFileRead (Just BookImport) "book.json" bookJson) baseModel
                    in
                    Expect.all
                        [ \m -> Expect.equal Nothing m.modalAlert
                        , \m -> Expect.equal 2 (bookCountInCurrentShelf m)
                        ]
                        next

            , test "AllImport に 全体JSON（新形式）を入力すると復元される" <|
                \_ ->
                    let
                        next =
                            run (JsonFileRead (Just AllImport) "backup.json" allJson) baseModel
                    in
                    Expect.all
                        [ \m -> Expect.equal Nothing m.modalAlert
                        , \m -> Expect.equal twoPageModel.present m.present
                        ]
                        next

            , test "AllImport に 全体JSON（旧形式）を入力すると復元される" <|
                \_ ->
                    let
                        next =
                            run (JsonFileRead (Just AllImport) "legacy.json" legacyAllJson) baseModel
                    in
                    Expect.all
                        [ \m -> Expect.equal Nothing m.modalAlert
                        , \m -> Expect.equal twoPageModel.present m.present
                        ]
                        next
            ]

        , describe "異常系（場所違い・未指定・不正JSON）"
            [ test "ShelfImport × 本JSON → 拒否＋アラート" <|
                \_ -> expectRejected (Just ShelfImport) "book.json" bookJson
            , test "ShelfImport × 全体JSON（新形式） → 拒否＋アラート" <|
                \_ -> expectRejected (Just ShelfImport) "all.json" allJson
            , test "ShelfImport × 全体JSON（旧形式） → 拒否＋アラート" <|
                \_ -> expectRejected (Just ShelfImport) "legacy.json" legacyAllJson
            , test "BookImport × 本棚JSON → 拒否＋アラート" <|
                \_ -> expectRejected (Just BookImport) "shelf.json" shelfJson
            , test "BookImport × 全体JSON（新形式） → 拒否＋アラート" <|
                \_ -> expectRejected (Just BookImport) "all.json" allJson
            , test "BookImport × 全体JSON（旧形式） → 拒否＋アラート" <|
                \_ -> expectRejected (Just BookImport) "legacy.json" legacyAllJson
            , test "AllImport × 本棚JSON → 拒否＋アラート" <|
                \_ -> expectRejected (Just AllImport) "shelf.json" shelfJson
            , test "AllImport × 本JSON → 拒否＋アラート" <|
                \_ -> expectRejected (Just AllImport) "book.json" bookJson
            , test "Nothing（ターゲット未指定）× 本JSON → 拒否＋アラート" <|
                \_ -> expectRejected Nothing "book.json" bookJson
            , test "Nothing（ターゲット未指定）× 旧形式全体JSON → 拒否＋アラート" <|
                \_ -> expectRejected Nothing "legacy.json" legacyAllJson
            , test "壊れたJSON文字列 → 拒否＋アラート" <|
                \_ -> expectRejected (Just BookImport) "broken.json" "{ invalid json"
            , test "空文字 → 拒否＋アラート" <|
                \_ -> expectRejected (Just AllImport) "empty.json" ""
            ]
        ]



-- 3. ページ (.txt / .md) 入力・ZIPペイロードテスト


pageAndZipTests : Test
pageAndZipTests =
    describe "3. ページ (.txt / .md) 入力と ZIPペイロード生成"
        [ test "Markdown見出し付き単一ファイルは、見出しをタイトルにして末尾に追加・選択される" <|
            \_ ->
                let
                    next =
                        run (PageContentLoaded "note.md" "# Imported Heading\nContent body") baseModel
                in
                Expect.all
                    [ \m -> Expect.equal 2 (pageCount m)
                    , \m -> Expect.equal 1 m.present.currentPageIndex
                    , \m ->
                        Helper.getCurrentPage m.present
                            |> Maybe.map (\p -> ( p.title, p.content ))
                            |> Expect.equal (Just ( "Imported Heading", "# Imported Heading\nContent body" ))
                    ]
                    next

        , test "見出しなしテキストファイルは Page N のタイトルで追加される" <|
            \_ ->
                let
                    next =
                        run (PageContentLoaded "plain.txt" "Just plain text") baseModel
                in
                Helper.getCurrentPage next.present
                    |> Maybe.map (\p -> ( p.title, p.content ))
                    |> Expect.equal (Just ( "Page 2", "Just plain text" ))

        , test "空文字ファイルはデフォルト本文と Page N タイトルで補完される" <|
            \_ ->
                let
                    next =
                        run (PageContentLoaded "empty.txt" "") baseModel
                in
                Helper.getCurrentPage next.present
                    |> Maybe.map (\p -> ( p.title, p.content ))
                    |> Expect.equal (Just ( "Page 2", "# NewPage\n\n" ))

        , test "複数ファイル一括読み込み (PagesContentLoaded) で順番通りに追加され、最初の追加ページが選択される" <|
            \_ ->
                let
                    items =
                        [ ( "a.md", "# Alpha\nA body" )
                        , ( "b.txt", "Beta body" )
                        , ( "c.md", "# Gamma\nC body" )
                        ]

                    next =
                        run (PagesContentLoaded items) baseModel

                    titles =
                        Helper.getCurrentBook next.present
                            |> Maybe.map (.pages >> List.map .title)
                            |> Maybe.withDefault []
                in
                Expect.all
                    [ \_ -> Expect.equal [ "First Page", "Alpha", "Page 3", "Gamma" ] titles
                    , \_ -> Expect.equal 1 next.present.currentPageIndex
                    ]
                    ()

        , test "ZIPペイロード生成時に禁止文字がサニタイズされ .txt / .md パスが作られる" <|
            \_ ->
                let
                    book =
                        { id = "bz"
                        , title = "My:Book/1"
                        , pages = [ { id = "pz", title = "T", content = "# Sec*1?\nBody" } ]
                        }

                    payload =
                        Helper.bookZipPayload book
                in
                Expect.equal
                    [ { path = "My-Book-1/text_files/01_Sec-1-.txt", content = "# Sec*1?\nBody" }
                    , { path = "My-Book-1/markdown_files/01_Sec-1-.md", content = "# Sec*1?\nBody" }
                    ]
                    payload.entries
        ]



-- 4. UNDO / REDO テスト


undoRedoTests : Test
undoRedoTests =
    let
        expectSingleUndoRedo label actionMsg startModel checkChanged =
            test (label ++ " が1回のUNDOで戻り、REDOでやり直せる") <|
                \_ ->
                    let
                        afterAction =
                            run actionMsg startModel

                        afterUndo =
                            run Undo afterAction

                        afterRedo =
                            run Redo afterUndo
                    in
                    Expect.all
                        [ \_ -> checkChanged afterAction
                        , \_ -> Expect.equal startModel.present afterUndo.present
                        , \_ -> Expect.equal afterAction.present afterRedo.present
                        ]
                        ()
    in
    describe "4. UNDO / REDO テスト"
        [ describe "単発操作"
            [ expectSingleUndoRedo "CreateShelf" CreateShelf baseModel <|
                \m -> Expect.equal 2 (List.length m.present.shelves)
            , expectSingleUndoRedo "DeleteShelf" (DeleteShelf "s1") baseModel <|
                \m -> Expect.equal 0 (List.length m.present.shelves)
            , expectSingleUndoRedo "CreateBook" CreateBook baseModel <|
                \m -> Expect.equal 2 (bookCountInCurrentShelf m)
            , expectSingleUndoRedo "DeleteBook" (DeleteBook "b1") baseModel <|
                \m -> Expect.equal 0 (bookCountInCurrentShelf m)
            , expectSingleUndoRedo "CreatePage" (CreatePage 1) baseModel <|
                \m -> Expect.equal 2 (pageCount m)
            , expectSingleUndoRedo "CreateNextPage" (CreateNextPage 1) baseModel <|
                \m -> Expect.equal 2 (pageCount m)
            , expectSingleUndoRedo "DeletePage" (DeletePage "p1") twoPageModel <|
                \m -> Expect.equal 1 (pageCount m)
            , expectSingleUndoRedo "DuplicatePage" (DuplicatePage 0) baseModel <|
                \m -> Expect.equal 2 (pageCount m)
            , expectSingleUndoRedo "ReorderPages" (ReorderPages 0 1) twoPageModel <|
                \m ->
                    Helper.getCurrentBook m.present
                        |> Maybe.map (.pages >> List.map .id)
                        |> Expect.equal (Just [ "p2", "p1" ])
            , expectSingleUndoRedo "AddGuideShelf" AddGuideShelf baseModel <|
                \m -> Expect.equal 2 (List.length m.present.shelves)
            , test "EditSubmit（タイトル編集）が1回のUNDOで戻り、REDOでやり直せる" <|
                \_ ->
                    let
                        afterEdit =
                            baseModel
                                |> run (EditBegin BookTitle "b1" "Book 1")
                                |> run (EditUpdate "Renamed Book")
                                |> run EditSubmit

                        afterUndo =
                            run Undo afterEdit

                        afterRedo =
                            run Redo afterUndo
                    in
                    Expect.all
                        [ \_ ->
                            Helper.getCurrentBook afterEdit.present
                                |> Maybe.map .title
                                |> Expect.equal (Just "Renamed Book")
                        , \_ -> Expect.equal baseModel.present afterUndo.present
                        , \_ -> Expect.equal afterEdit.present afterRedo.present
                        ]
                        ()
            ]

        , describe "ファイルインポート操作"
            [ expectSingleUndoRedo
                "本棚JSONインポート"
                (JsonFileRead (Just ShelfImport) "s.json" (JsonConverter.encodeExportShelf sampleShelf))
                baseModel
                (\m -> Expect.equal 2 (List.length m.present.shelves))
            , expectSingleUndoRedo
                "本JSONインポート"
                (JsonFileRead (Just BookImport) "b.json" (JsonConverter.encodeExportBook sampleBook))
                baseModel
                (\m -> Expect.equal 2 (bookCountInCurrentShelf m))
            , expectSingleUndoRedo
                "全体バックアップインポート"
                (JsonFileRead (Just AllImport) "all.json" (JsonConverter.encodeExportAll twoPageModel))
                baseModel
                (\m -> Expect.equal twoPageModel.present m.present)
            , expectSingleUndoRedo
                "単一ページインポート"
                (PageContentLoaded "p.md" "# Single\nBody")
                baseModel
                (\m -> Expect.equal 2 (pageCount m))
            , expectSingleUndoRedo
                "複数ページ一括インポート（1回のUNDOで全ページ戻る）"
                (PagesContentLoaded [ ( "1.md", "# P1" ), ( "2.md", "# P2" ), ( "3.md", "# P3" ) ])
                baseModel
                (\m -> Expect.equal 4 (pageCount m))
            ]

        , describe "エディタ連続入力（タイピングセッション）"
            [ test "連続 EditorInput → CommitTypingSession の後、1回のUNDOで入力前まで戻る" <|
                \_ ->
                    let
                        edited =
                            baseModel
                                |> run (EditorInput "# First Page\nA")
                                |> run (EditorInput "# First Page\nAB")
                                |> run (EditorInput "# First Page\nABC")
                                |> run (CommitTypingSession 3)

                        afterUndo =
                            run Undo edited

                        afterRedo =
                            run Redo afterUndo
                    in
                    Expect.all
                        [ \_ -> Expect.equal 1 (List.length edited.past)
                        , \_ -> Expect.equal Nothing edited.typingSessionBaseline
                        , \_ -> Expect.equal baseModel.present afterUndo.present
                        , \_ -> Expect.equal edited.present afterRedo.present
                        ]
                        ()

            , test "古いカウンタの CommitTypingSession は無視され確定しない" <|
                \_ ->
                    let
                        mid =
                            baseModel
                                |> run (EditorInput "A")
                                |> run (EditorInput "AB")
                                |> run (EditorInput "ABC")
                                |> run (CommitTypingSession 1)
                    in
                    Expect.all
                        [ \m -> Expect.equal 0 (List.length m.past)
                        , \m -> Expect.notEqual Nothing m.typingSessionBaseline
                        ]
                        mid

            , test "デバウンス確定前に直接 UNDO しても1回で入力前まで戻る" <|
                \_ ->
                    let
                        afterUndo =
                            baseModel
                                |> run (EditorInput "Draft 1")
                                |> run (EditorInput "Draft 2")
                                |> run Undo
                    in
                    Expect.equal baseModel.present afterUndo.present

            , test "入力途中に SelectPage / ChangeMode ViewMode すると確定し、次のUNDOで入力前まで戻る" <|
                \_ ->
                    let
                        afterSwitch =
                            twoPageModel
                                |> run (EditorInput "Edited Page 1")
                                |> run (SelectPage 1)
                                |> run (ChangeMode ViewMode)

                        afterUndo =
                            run Undo afterSwitch
                    in
                    Expect.all
                        [ \_ -> Expect.equal Nothing afterSwitch.typingSessionBaseline
                        , \_ -> Expect.equal twoPageModel.present afterUndo.present
                        ]
                        ()

            , test "変更後に元の内容へ戻して確定した場合は履歴を積まない" <|
                \_ ->
                    let
                        reverted =
                            baseModel
                                |> run (EditorInput "Temporary")
                                |> run (EditorInput samplePage1.content)
                                |> run (CommitTypingSession 2)
                    in
                    Expect.all
                        [ \m -> Expect.equal 0 (List.length m.past)
                        , \m -> Expect.equal Nothing m.typingSessionBaseline
                        ]
                        reverted
            ]

        , describe "境界・エッジケース"
            [ test "past が空のとき UNDO しても状態が変わらない" <|
                \_ ->
                    let
                        next =
                            run Undo baseModel
                    in
                    Expect.all
                        [ \m -> Expect.equal baseModel.present m.present
                        , \m -> Expect.equal [] m.future
                        ]
                        next

            , test "future が空のとき REDO しても状態が変わらない" <|
                \_ ->
                    let
                        next =
                            run Redo baseModel
                    in
                    Expect.equal baseModel.present next.present

            , test "UNDO後に新しい操作を行うと future がクリアされる" <|
                \_ ->
                    let
                        next =
                            baseModel
                                |> run CreateShelf
                                |> run Undo
                                |> run CreateBook
                    in
                    Expect.all
                        [ \m -> Expect.equal [] m.future
                        , \m -> Expect.equal m.present (run Redo m).present
                        ]
                        next

            , test "履歴上限は100件を超えない" <|
                \_ ->
                    let
                        after105 =
                            List.repeat 105 (CreatePage 0)
                                |> List.foldl run baseModel
                    in
                    Expect.equal 100 (List.length after105.past)
            ]
        ]

consistencyTests : Test
consistencyTests =
    describe "5. 状態整合性・存在しない本ガードテスト"
        [ test "開いている本を含む本棚を削除したら currentBookId が Nothing になり PageView から抜ける" <|
            \_ ->
                let
                    afterDelete =
                        run (DeleteShelf "s1") baseModel
                in
                Expect.all
                    [ \m -> Expect.equal Nothing m.present.currentBookId
                    , \m -> Expect.equal 0 m.present.currentPageIndex
                    , \m -> Expect.notEqual PageView m.mainViewMode
                    ]
                    afterDelete

        , test "開いている本を削除したら PageView から抜ける" <|
            \_ ->
                let
                    afterDelete =
                        run (DeleteBook "b1") baseModel
                in
                Expect.all
                    [ \m -> Expect.equal Nothing m.present.currentBookId
                    , \m -> Expect.equal (ShelfDetailView "s1") m.mainViewMode
                    ]
                    afterDelete

        , test "同じ本棚JSONを2回インポートしても中の Book ID が重複しない" <|
            \_ ->
                let
                    shelfJson =
                        JsonConverter.encodeExportShelf sampleShelf

                    afterImport =
                        baseModel
                            |> run (JsonFileRead (Just ShelfImport) "s.json" shelfJson)
                            |> run (JsonFileRead (Just ShelfImport) "s.json" shelfJson)

                    allBookIds =
                        afterImport.present.shelves
                            |> List.concatMap .books
                            |> List.map .id
                in
                Expect.equal 3 (List.length allBookIds)
                    |> (\_ ->
                            let
                                uniqueCount =
                                    List.foldl
                                        (\id acc -> if List.member id acc then acc else id :: acc)
                                        []
                                        allBookIds
                                        |> List.length
                            in
                            Expect.equal 3 uniqueCount
                       )

        , test "CreateBook 直後に UNDO しても存在しない本の PageView のまま残らない" <|
            \_ ->
                let
                    noBookModel =
                        run (DeleteBook "b1") baseModel

                    afterCreateAndUndo =
                        noBookModel
                            |> run CreateBook
                            |> run Undo
                in
                Expect.all
                    [ \m -> Expect.equal Nothing m.present.currentBookId
                    , \m -> Expect.notEqual PageView m.mainViewMode
                    ]
                    afterCreateAndUndo
        ]
