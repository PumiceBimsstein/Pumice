module View.MobileMainArea exposing (..)


import Domain.Helper exposing (..)
import Domain.Selector exposing (..)
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import Json.Decode as Decode
import Json.Encode as E
import Type exposing (..)
import View.AlertModal exposing (viewAlertModal)
import View.Cards exposing (shelfGrid, viewShelfBookGrid)
import View.Markdown
import View.MobileFooter exposing (viewMobileFooter)
import View.Reorder exposing (viewReorder)
import View.Style as Style exposing (..)
import View.TitleEditModal exposing (viewTitleEditModal)
import View.ViewHelper exposing (viewEmptyState)


viewMainArea : Model -> Html Msg
viewMainArea model =
    div
        [ id "main-content-area"
        , class "w-full h-full flex flex-col relative overflow-hidden"
        ]
        [ case model.mainViewMode of
            ShelfListView ->
                shelfListView model

            ShelfDetailView shelfId ->
                shelfDetailView model shelfId

            PageView ->
                pageContentView model
        , viewTitleEditModal model
        , viewAlertModal model
        ]


-- MARK: 本棚一覧ビュー


shelfListView : Model -> Html Msg
shelfListView model =
    div
        (class (tw [ "flex-1 px-4 py-6 overflow-y-auto", (basecolors model.colorTheme).bg ])
            :: Style.scrollbarStyle model.colorTheme
        )
        [ shelfListHeader model
        , shelfGrid model model.present.shelves
        ]


shelfListHeader : Model -> Html Msg
shelfListHeader model =
    let
        shelfCount =
            List.length model.present.shelves

        theme =
            model.colorTheme
    in
    div [ class "flex items-end justify-between mb-6 pb-3 border-b border-black/10 dark:border-white/10" ]
        [ div [ class "flex items-baseline gap-2" ]
            [ h2
                [ class (tw [ "text-xl font-bold leading-none opacity-85", (basecolors theme).text ])
                , style "font-family" (basecolors theme).fontDeco
                ]
                [ text "Library" ]
            , span [ class (tw [ "text-xs font-mono opacity-75", (basecolors theme).text ]) ]
                [ text (String.fromInt shelfCount ++ " Shelves") ]
            ]
        , div [ class "flex items-center gap-2 font-mono text-xs" ]
            [ button
                [ class (menuButtonStyle theme)
                , onClick (RequestImport ShelfImport)
                ]
                [ text "Import" ]
            , span [ class (menuButtonStyle theme) ] [ text "/" ]
            , button
                [ class (menuButtonStyle theme)
                , onClick CreateShelf
                ]
                [ text "+ Shelf" ]
            ]
        ]


-- MARK: 本の一覧ビュー


shelfDetailView : Model -> String -> Html Msg
shelfDetailView model shelfId =
    let
        maybeShelf =
            model.present.shelves
                |> List.filter (\s -> s.id == shelfId)
                |> List.head
    in
    case maybeShelf of
        Just shelf ->
            div
                (class (tw [ "flex-1 px-4 py-6 overflow-y-auto", (basecolors model.colorTheme).bg, (basecolors model.colorTheme).text ])
                    :: Style.scrollbarStyle model.colorTheme
                )
                [ shelfDetailHeader model shelf
                , viewShelfBookGrid model shelf.books
                ]

        Nothing ->
            viewEmptyState model


shelfDetailHeader : Model -> Shelf -> Html Msg
shelfDetailHeader model shelf =
    let
        theme =
            model.colorTheme
    in
    div [ class "flex items-end justify-between mb-6 pb-3 border-b border-black/10 dark:border-white/10" ]
        [ div [ class "flex flex-col gap-1 min-w-0" ]
            [ button
                [ class (tw [ "text-xs font-mono opacity-85 text-left w-fit", (basecolors theme).accent ])
                , onClick (ChangeMainView ShelfListView)
                ]
                [ text "‹ Library" ]
            , div [ class "flex items-baseline gap-2 mt-1 min-w-0" ]
                [ h2
                    [ class (tw [ "text-xl font-bold leading-none truncate opacity-85", (basecolors theme).text ])
                    , style "font-family" (basecolors theme).fontDeco
                    ]
                    [ text shelf.name ]
                , span [ class (tw [ "text-xs font-mono opacity-75 shrink-0", (basecolors theme).text ]) ]
                    [ text (String.fromInt (List.length shelf.books) ++ " Books") ]
                ]
            ]
        , div [ class "flex items-center gap-2 font-mono text-xs shrink-0 ml-2" ]
            [ button
                [ class (menuButtonStyle theme)
                , onClick (RequestImport BookImport)
                ]
                [ text "Import" ]
            , span [ class (menuButtonStyle theme) ] [ text "/" ]
            , button
                [ class (menuButtonStyle theme)
                , onClick CreateBook
                ]
                [ text "+ Book" ]
            ]
        ]


menuButtonStyle : ColorTheme -> String
menuButtonStyle theme =
    tw [ "text-xs cursor-pointer bg-transparent border-0 p-0 opacity-80", (basecolors theme).accent ]


-- MARK: ページ閲覧・編集・並べ替え


pageContentView : Model -> Html Msg
pageContentView model =
    case getCurrentBook model.present of
        Nothing ->
            -- 本が未選択でもフッターから左サイドバーを開けるようにする場合、空表示とフッターを組み合わせることも可
            div [ class "flex flex-col w-full h-full" ]
                [ div [ class "flex-1 overflow-y-auto" ] [ viewEmptyState model ]
                , viewMobileFooter model Nothing
                ]

        Just book ->
            main_
                [ class (tw [ "flex flex-col w-full h-full overflow-hidden", (basecolors model.colorTheme).bg ]) ]
                [ centralArea model book
                , viewMobileFooter model (Just book)
                ]


centralArea : Model -> Book -> Html Msg
centralArea model book =
    let
        -- 閲覧モードのみスワイプによるページ送りを付与（編集中のテキスト選択・Reorder操作と干渉させないため）
        swipeAttrs =
            if model.mode == ViewMode then
                [ on "touchstart" touchStartDecoder
                , on "touchend" touchEndDecoder
                ]

            else
                []
    in
    div
        ([ id "page-view-area"
         , class "flex-1 w-full relative overflow-y-auto"
         , on "scroll" (Decode.map (OnScroll "page-view-area") scrollDecoder)
         ]
            ++ swipeAttrs
            ++ Style.scrollbarStyle model.colorTheme
        )
        [ viewContentBody model book ]


viewContentBody : Model -> Book -> Html Msg
viewContentBody model book =
    let
        currentPage =
            getCurrentPage model.present
    in
    div [ class "w-full h-full" ]
        [ case model.mode of
            ViewMode ->
                currentPage
                    |> Maybe.map (viewMarkdownView model book)
                    |> Maybe.withDefault (text "")

            EditMode ->
                viewEditor model currentPage

            ReorderMode ->
                viewReorder model book
        ]


viewMarkdownView : Model -> Book -> Page -> Html Msg
viewMarkdownView model book page =
    div
        [ id "markdown-container"
        , class "w-full min-h-full px-4 pb-12"
        ]
        [ viewDocumentTopBreadcrumb model book
        , View.Markdown.render
            model.colorTheme
            model.renderStyle
            model.fontSize
            model.searchText
            page.content
        ]


viewDocumentTopBreadcrumb : Model -> Book -> Html Msg
viewDocumentTopBreadcrumb model book =
    let
        theme =
            model.colorTheme

        shelfName =
            getCurrentShelf model.present
                |> Maybe.map .name
                |> Maybe.withDefault "Library"

        shelfId =
            model.present.currentShelfId
    in
    div
        [ class "pt-5 pb-2.5 flex items-baseline gap-2 font-mono text-xs border-b border-black/10 dark:border-white/10 opacity-85"
        , style "font-family" (basecolors theme).fontDeco
        ]
        [ button
            [ class (tw [ "truncate max-w-[130px]", (basecolors theme).accent ])
            , onClick (ChangeMainView (ShelfDetailView shelfId))
            ]
            [ text shelfName ]
        , span [ class (tw [ "opacity-40 select-none", (basecolors theme).text ]) ] [ text "›" ]
        , button
            [ class (tw [ "font-bold text-sm truncate text-left", (basecolors theme).text ])
            , onClick (EditBegin BookTitle book.id book.title) -- スマホはタップで名前変更
            ]
            [ text book.title ]
        ]


viewEditor : Model -> Maybe Page -> Html Msg
viewEditor model currentPage =
    let
        content =
            currentPage
                |> Maybe.map .content
                |> Maybe.withDefault ""

        editorScrollDecoder =
            Decode.map
                (\ratio ->
                    OnScroll "editor-area"
                        { scene = { width = 0, height = 1 }
                        , viewport = { x = 0, y = ratio, width = 0, height = 1 }
                        }
                )
                (Decode.at [ "detail", "ratio" ] Decode.float)
    in
    node "codemirror-editor"
        [ id "editor-area"
        , property "content" (E.string content)
        , property "theme" (E.string (colorThemeToString model.colorTheme))
        , property "fontSize" (E.int (fontSizeToNumber model.fontSize))
        , on "editor-scroll" editorScrollDecoder
        , on "editor-change" (Decode.map EditorInput (Decode.at [ "detail" ] Decode.string))
        , stopPropagationOn "keydown" (Decode.succeed ( NoOp, True ))
        ]
        []


-- MARK: スワイプ検出用デコーダー


touchStartDecoder : Decode.Decoder Msg
touchStartDecoder =
    Decode.map2 TouchStart
        (Decode.at [ "touches", "0", "clientX" ] Decode.float)
        (Decode.at [ "touches", "0", "clientY" ] Decode.float)


touchEndDecoder : Decode.Decoder Msg
touchEndDecoder =
    Decode.map2 TouchEnd
        (Decode.at [ "changedTouches", "0", "clientX" ] Decode.float)
        (Decode.at [ "changedTouches", "0", "clientY" ] Decode.float)
