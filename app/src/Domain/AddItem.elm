module Domain.AddItem exposing (..)

import Type exposing (..)
import Domain.Helper exposing (..)
import Domain.Guide exposing (guideShelf, guideBook, guidePage1, guidePage2, guidePage3)
import Random
import Uuid.Barebones exposing (uuidStringGenerator)
import File exposing (File)
import Task
import Json.Decode as Decode
import JsonConverter exposing (..)

-- ModelのSeedを進めて新しいUUIDを1つ取り出す
stepUuid : Model -> ( String, Model )
stepUuid model =
    let
        ( uuid, nextSeed ) =
            Random.step uuidStringGenerator model.seed
    in
    ( uuid, { model | seed = nextSeed } )


-- 新規本棚びブックを積んで AppState に追加
initShelfWithBook : String -> String -> AppState -> AppState
initShelfWithBook shelfId bookId state =
    let
        newBook =
            { id = bookId, title = "New Book", pages = [] }

        newShelf =
            { id = shelfId, name = "New Shelf", books = [ newBook ] }
    in
    { state
        | shelves = state.shelves ++ [ newShelf ]
        , currentShelfId = shelfId
        , currentBookId = Just bookId
        , currentPageIndex = 0
    }


-- 指定したブックを選択状態にする
selectBookInState : String -> AppState -> AppState
selectBookInState bookId state =
    { state
        | currentBookId = Just bookId
        , currentPageIndex = 0
    }


--MARK:ファイルインポート

-- ドロップされたファイル群の拡張子と、現在の画面モードを照合して振り分ける

handleFilesDropped : List File -> Model -> ( Model, Cmd Msg )
handleFilesDropped files model =
    if List.isEmpty files then
        ( model, Cmd.none )

    else if model.mainViewMode == PageView && model.mode == EditMode then
        -- EDITモードではCodeMirror標準機能を優先し、ページ作成等のドロップを受け付けない
        ( model, Cmd.none )

    else
        let
            getExt file =
                File.name file
                    |> String.split "."
                    |> List.reverse
                    |> List.head
                    |> Maybe.withDefault ""
                    |> String.toLower

            classify file acc =
                let
                    fileName =
                        File.name file

                    ext =
                        getExt file
                in
                if ext == "txt" || ext == "md" then
                    case model.mainViewMode of
                        PageView ->
                            { acc | pageFiles = acc.pageFiles ++ [ file ] }

                        _ ->
                            { acc
                                | errors =
                                    acc.errors
                                        ++ [ "「" ++ fileName ++ "」はテキストファイルです。\n本を開いたページ画面でのみドロップできます。" ]
                            }

                else if ext == "json" then
                    case model.mainViewMode of
                        ShelfListView ->
                            { acc | jsonCmds = acc.jsonCmds ++ [ Task.perform (JsonFileRead (Just ShelfImport) fileName) (File.toString file) ] }

                        ShelfDetailView _ ->
                            { acc | jsonCmds = acc.jsonCmds ++ [ Task.perform (JsonFileRead (Just BookImport) fileName) (File.toString file) ] }

                        PageView ->
                            { acc
                                | errors =
                                    acc.errors
                                        ++ [ "「" ++ fileName ++ "」は JSON データです。\n本棚一覧（Category）または本一覧（Books）画面でドロップしてください。" ]
                            }

                else
                    { acc
                        | errors =
                            acc.errors
                                ++ [ "「" ++ fileName ++ "」は対応していないファイル形式です。\n（.txt, .md, .json に対応しています）" ]
                    }

            result =
                List.foldl classify { pageFiles = [], jsonCmds = [], errors = [] } files

            pageCmd =
                if List.isEmpty result.pageFiles then
                    Cmd.none

                else
                    result.pageFiles
                        |> List.map
                            (\file ->
                                File.toString file
                                    |> Task.map (\content -> ( File.name file, content ))
                            )
                        |> Task.sequence
                        |> Task.perform PagesContentLoaded

            allCmds =
                Cmd.batch (pageCmd :: result.jsonCmds)

            nextModel =
                case result.errors of
                    [] ->
                        model

                    errs ->
                        { model | modalAlert = Just (String.join "\n\n" errs) }
        in
        ( nextModel, allCmds )


-- 複数ページを「1回の操作（1回のUNDO対象）」として順番通りに追加する
processMultiplePageContents : List ( String, String ) -> Model -> ( Model, Cmd Msg )
processMultiplePageContents items model =
    case ( items, getCurrentBook model.present ) of
        ( [], _ ) ->
            ( model, Cmd.none )

        ( _, Nothing ) ->
            ( model, Cmd.none )

        ( _, Just book ) ->
            let
                startIndex =
                    List.length book.pages

                folder ( fileName, fullContent ) ( idx, accModel ) =
                    let
                        nextModel =
                            { accModel
                                | pageCreationBuffer = [ fullContent ]
                                , pageCreationTitle = fileName
                            }
                                |> buildPage idx
                    in
                    ( idx + 1, nextModel )

                ( _, builtModel ) =
                    List.foldl folder ( startIndex, pushToHistory model ) items

                newModel =
                    builtModel
                        |> applyPageSelection startIndex
            in
            notifyAndSave newModel


-- インポートデータ内の全Book / 全PageのIDを再発行してID衝突を防ぐ
assignNewIdsToBook : Book -> Model -> ( Book, Model )
assignNewIdsToBook book model =
    let
        ( newBookId, m1 ) =
            stepUuid model

        ( newPagesRev, m2 ) =
            List.foldl
                (\page ( acc, accM ) ->
                    let
                        ( newPageId, nextM ) =
                            stepUuid accM
                    in
                    ( { page | id = newPageId } :: acc, nextM )
                )
                ( [], m1 )
                book.pages
    in
    ( { book | id = newBookId, pages = List.reverse newPagesRev }, m2 )


assignNewIdsToShelf : Shelf -> Model -> ( Shelf, Model )
assignNewIdsToShelf shelf model =
    let
        ( newShelfId, m1 ) =
            stepUuid model

        ( newBooksRev, m2 ) =
            List.foldl
                (\book ( acc, accM ) ->
                    let
                        ( updatedBook, nextM ) =
                            assignNewIdsToBook book accM
                    in
                    ( updatedBook :: acc, nextM )
                )
                ( [], m1 )
                shelf.books
    in
    ( { shelf | id = newShelfId, books = List.reverse newBooksRev }, m2 )



-- JSONの内容を解析して適切なインポート処理を実行するヘルパー関数
-- JSON の中身（Book / Shelf / All）と画面側の期待（ImportTarget）を照合して弾く
handleJsonContent : Maybe ImportTarget -> String -> String -> Model -> ( Model, Cmd Msg )
handleJsonContent maybeTarget fileName content model =
    case Decode.decodeString JsonConverter.decodeImportPayload content of
        Ok parsed ->
            case ( maybeTarget, parsed ) of
                -- 1. 本棚一覧画面（ShelfImport）: 本棚データのみ許可、全体バックアップや本データは弾く
                ( Just ShelfImport, JsonConverter.ParsedShelf shelf ) ->
                    let
                        ( reIdShelf, m1 ) =
                            assignNewIdsToShelf shelf model
                    in
                    m1 |> updatePresent (appendShelfData reIdShelf) |> notifyAndSave

                ( Just ShelfImport, JsonConverter.ParsedAll _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は全体バックアップデータです。\n本棚データ（Category）のインポート場所からは読み込めません。\nサイドバーの「File ▾」メニューからインポートしてください。") }
                    , Cmd.none
                    )

                ( Just ShelfImport, JsonConverter.ParsedBook _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は本データです。\n本棚を開いた画面（Books）で読み込んでください。") }
                    , Cmd.none
                    )

                -- 2. 本一覧画面（BookImport）: 本データのみ許可
                ( Just BookImport, JsonConverter.ParsedBook book ) ->
                    let
                        ( reIdBook, m1 ) =
                            assignNewIdsToBook book model
                    in
                    m1 |> updatePresent (appendBookData reIdBook) |> notifyAndSave

                ( Just BookImport, JsonConverter.ParsedShelf _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は本棚データです。\n本棚一覧（Category）画面で読み込んでください。") }
                    , Cmd.none
                    )

                ( Just BookImport, JsonConverter.ParsedAll _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は全体バックアップデータです。\n本一覧画面からは読み込めません。\nサイドバーの「File ▾」メニューからインポートしてください。") }
                    , Cmd.none
                    )

                -- 3. 全体バックアップ（AllImport）: 全体バックアップのみ許可
                ( Just AllImport, JsonConverter.ParsedAll importedModel ) ->
                    applyImportedModel model importedModel |> notifyAndSave

                ( Just AllImport, JsonConverter.ParsedBook _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は本データです。\n全体バックアップの場所からは読み込めません。") }
                    , Cmd.none
                    )

                ( Just AllImport, JsonConverter.ParsedShelf _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は本棚データです。\n全体バックアップの場所からは読み込めません。") }
                    , Cmd.none
                    )

                -- その他（ターゲット未指定の場合）
                ( Nothing, _ ) ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は直接ドロップできません。\n対応するメニューや画面からインポートしてください。") }
                    , Cmd.none
                    )

        Err _ ->
            -- 旧形式の全体バックアップ（生のModel JSON）も、AllImport 以外では弾く
            case Decode.decodeString JsonConverter.decodeAnyAllBackup content of
                Ok importedModel ->
                    case maybeTarget of
                        Just AllImport ->
                            applyImportedModel model importedModel |> notifyAndSave

                        Just ShelfImport ->
                            ( { model | modalAlert = Just ("「" ++ fileName ++ "」は全体バックアップデータです。\n本棚データ（Category）のインポート場所からは読み込めません。\nサイドバーの「File ▾」メニューからインポートしてください。") }
                            , Cmd.none
                            )

                        Just BookImport ->
                            ( { model | modalAlert = Just ("「" ++ fileName ++ "」は全体バックアップデータです。\n本一覧画面からは読み込めません。\nサイドバーの「File ▾」メニューからインポートしてください。") }
                            , Cmd.none
                            )

                        Nothing ->
                            ( { model | modalAlert = Just ("「" ++ fileName ++ "」は全体バックアップデータです。\nサイドバーの「File ▾」メニューからインポートしてください。") }
                            , Cmd.none
                            )

                Err _ ->
                    ( { model | modalAlert = Just ("「" ++ fileName ++ "」は正しくないJSONファイル、または形式が不正です。") }
                    , Cmd.none
                    )


-- ファイル名と内容から新しいページを挿入
processPageContent : String -> String -> Model -> ( Model, Cmd Msg )
processPageContent fileName fullContent model =
    case getCurrentBook model.present of
        Nothing ->
            ( model, Cmd.none )

        Just book ->
            let
                insertIndex =
                    List.length book.pages

                newModel =
                    { model
                        | pageCreationBuffer = [ fullContent ]
                        , pageCreationTitle = fileName
                    }
                        |> pushToHistory
                        |> buildPage insertIndex
                        |> applyPageSelection insertIndex
            in
            notifyAndSave newModel


--MARK:Shelf追加
createShelf : Model -> Model
createShelf model =
    let
        ( shelfId, m1 ) =
            stepUuid (pushToHistory model)

        ( bookId, m2 ) =
            stepUuid m1

        newPresent =
            initShelfWithBook shelfId bookId m2.present
    in
    { m2 | present = newPresent }
        |> buildPage 0


createBook : Model -> Model
createBook model =
    let
        ( bookId, m1 ) =
            stepUuid (pushToHistory model)

        newPresent =
            m1.present
                |> addBookToCurrentShelf bookId
                |> selectBookInState bookId
    in
    { m1 | present = newPresent }
        |> setMode EditMode
        |> buildPage 0

--MARK:GuideをShelfとして追加

addGuideShelf : Model -> Model
addGuideShelf model =
    let
        historyModel =
            pushToHistory model

        -- ID の新規発行
        ( newShelfId, m1 ) = stepUuid historyModel
        ( newBookId, m2 ) = stepUuid m1
        ( p1Id, m3 ) = stepUuid m2
        ( p2Id, m4 ) = stepUuid m3
        ( p3Id, m5 ) = stepUuid m4

        newPages =
            [ { guidePage1 | id = p1Id }
            , { guidePage2 | id = p2Id }
            , { guidePage3 | id = p3Id }
            ]

        newBook =
            { guideBook | id = newBookId, pages = newPages }

        newShelf =
            { guideShelf | id = newShelfId, books = [ newBook ] }

        oldPresent =
            m5.present

        newPresent =
            { oldPresent
                | shelves = oldPresent.shelves ++ [ newShelf ]
                , currentShelfId = newShelfId
                , currentBookId = Just newBookId
                , currentPageIndex = 0
            }
    in
    { m5
        | present = newPresent
        , mainViewMode = PageView
        , mode = ViewMode
        , sidebarTab = TocTab
    }


--MARK:ページ追加
createPage : Int -> Model -> Model
createPage insertIndex model =
    model
        |> pushToHistory
        |> buildPage insertIndex

createNextPage : Int -> Model -> Model
createNextPage pageIndex model =
    model
        |> pushToHistory
        |> buildPage pageIndex
        |> applyPageSelection pageIndex
        |> setMode EditMode

selectCreatedPage : Int -> Model -> Model
selectCreatedPage index model =
    let
        present = model.present
    in
    { model | present = { present | currentPageIndex = index } }


buildPage : Int -> Model -> Model
buildPage insertIndex model =
    let
        ( newId, nextSeed ) =
            Random.step uuidStringGenerator model.seed

        content =
            List.head model.pageCreationBuffer
                |> Maybe.withDefault ""

        stepped =
            { model
                | seed = nextSeed
                , pageCreationBuffer = List.drop 1 model.pageCreationBuffer
            }
    in
    { stepped
        | present = addPageToCurrentBook newId insertIndex content stepped.present
    }


duplicatePageAt : Int -> Model -> Model
duplicatePageAt targetIndex model =
    let
        maybeTargetPage =
            getCurrentBook model.present
                |> Maybe.andThen (\book -> List.drop targetIndex book.pages |> List.head)
    in
    case maybeTargetPage of
        Just page ->
            let
                insertIndex =
                    targetIndex + 1
            in
            { model | pageCreationBuffer = [ page.content ] }
                |> pushToHistory
                |> buildPage insertIndex
                |> applyPageSelection insertIndex

        Nothing ->
            model


addPageToCurrentBook : String -> Int -> String -> AppState -> AppState
addPageToCurrentBook newId insertIndex content state =
    case state.currentBookId of
        Nothing ->
            state

        Just bookId ->
            let
                contents =
                    if content == "" then
                        "# NewPage\n\n"

                    else
                        content

                insertPage pages =
                    let
                        index =
                            clamp 0 (List.length pages) insertIndex

                        targetPage =
                            { id = newId, title = extractTitleFromContent index content, content = contents }
                    in
                    List.take index pages
                        ++ (targetPage :: List.drop index pages)
            in
            { state
                | shelves =
                    updateBookInShelves bookId (\b -> { b | pages = insertPage b.pages }) state.shelves
            }

