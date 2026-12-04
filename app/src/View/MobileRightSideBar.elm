module View.MobileRightSideBar exposing (viewMobileRightSidebar)

import Domain.Helper exposing (..)
import Domain.Selector exposing (..)
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (onClick)
import Icon exposing (..)
import Type exposing (..)
import View.Style as Style exposing (..)
import View.ViewHelper exposing (openDropdown, stopClickPropagation)


viewMobileRightSidebar : Model -> Html Msg
viewMobileRightSidebar model =
    let
        theme =
            model.colorTheme
    in
    aside
        [ class
            (tw
                [ "flex flex-col w-full h-full border-l overflow-y-auto"
                , (basecolors theme).surface
                , (basecolors theme).border
                , (basecolors theme).textMuted
                ]
            )
        ]
        [ -- 上部：閉じるボタン
          div [ class "flex justify-between items-center px-4 py-3 border-b border-gray-500/10" ]
            [ span
                [ class "text-xs font-mono font-bold tracking-wider opacity-70" ]
                [ text "SETTINGS & TOOLS" ]
            , button
                [ class (tw [ "text-xs font-mono px-2 py-1 border", (basecolors theme).borderBtn, (basecolors theme).rounded, (basecolors theme).text ])
                , onClick (SetMobileOverlay NoOverlay)
                ]
                [ text "Close ×" ]
            ]

        -- 中央：ボタン式の各種設定とツール
        , div [ class "flex-1 flex flex-col gap-5 p-4 overflow-y-auto" ]
            [ viewThemeButtons theme
            , viewRenderStyleButtons theme model.renderStyle
            , viewFontSizeButtons theme model.fontSize
            , viewPageActions model
            , viewFileMenu model
            ]

        -- 下部：ページ移動（スワイプと併用できるタップ用ボタン）と現在ページ表示
        , viewBottomPageControls model
        ]


-- MARK: ボタン化された設定項目


viewThemeButtons : ColorTheme -> Html Msg
viewThemeButtons current =
    div []
        [ p [ class "font-mono text-xs mb-2 opacity-75" ] [ text "THEME" ]
        , div [ class "grid grid-cols-3 gap-1.5" ]
            (List.map
                (\themeOption ->
                    let
                        label =
                            colorThemeToString themeOption
                    in
                    optionButton
                        current
                        (current == themeOption)
                        label
                        (ChangeColorTheme label)
                )
                [ Light, Dark, Magical ]
            )
        ]


viewRenderStyleButtons : ColorTheme -> RenderStyle -> Html Msg
viewRenderStyleButtons theme current =
    div []
        [ p [ class "font-mono text-xs mb-2 opacity-75" ] [ text "STYLE" ]
        , div [ class "grid grid-cols-2 gap-1.5" ]
            (List.map
                (\styleOption ->
                    let
                        label =
                            renderStyleToString styleOption
                    in
                    optionButton
                        theme
                        (current == styleOption)
                        label
                        (ChangeRenderStyle label)
                )
                [ Standard, Minimal, Academic, Mystical ]
            )
        ]


viewFontSizeButtons : ColorTheme -> FontSize -> Html Msg
viewFontSizeButtons theme current =
    div []
        [ p [ class "font-mono text-xs mb-2 opacity-75" ] [ text "FONT SIZE" ]
        , div [ class "grid grid-cols-3 gap-1.5" ]
            (List.map
                (\sizeOption ->
                    let
                        label =
                            fontSizeToString sizeOption
                    in
                    optionButton
                        theme
                        (current == sizeOption)
                        label
                        (ChangeFontSize label)
                )
                [ Small, Medium, Large ]
            )
        ]


optionButton : ColorTheme -> Bool -> String -> Msg -> Html Msg
optionButton theme isActive label msg =
    let
        stateClass =
            if isActive then
                tw [ (basecolors theme).primary, (basecolors theme).deco, "font-bold border-transparent" ]

            else
                tw [ (basecolors theme).borderBtn, (basecolors theme).text, "opacity-75 bg-transparent" ]
    in
    button
        [ class
            (tw
                [ "py-2 px-1 text-xs border text-center truncate transition-colors"
                , (basecolors theme).rounded
                , stateClass
                ]
            )
        , style "font-family" (basecolors theme).fontDeco
        , onClick msg
        ]
        [ text label ]


-- MARK: ページ操作（PAGES並べ替え・新規ページ・削除）


viewPageActions : Model -> Html Msg
viewPageActions model =
    let
        theme =
            model.colorTheme

        isReorder =
            model.mode == ReorderMode

        currentPageId =
            getCurrentPage model.present
                |> Maybe.map .id
                |> Maybe.withDefault ""
    in
    div [ class "flex flex-col gap-2 pt-2 border-t border-gray-500/15" ]
        [ -- PAGES（並べ替えモード）トグルボタン
          button
            [ class
                (tw
                    [ "w-full py-2.5 text-xs font-bold border"
                    , (basecolors theme).rounded
                    , if isReorder then
                        tw [ (basecolors theme).primary, (basecolors theme).deco ]
                      else
                        tw [ (basecolors theme).borderStrong, (basecolors theme).text ]
                    ]
                )
            , style "font-family" (basecolors theme).fontDeco
            , onClick
                (ChangeMode
                    (if isReorder then
                        ViewMode
                     else
                        ReorderMode
                    )
                )
            ]
            [ text
                (if isReorder then
                    "Exit PAGES Mode"
                 else
                    "PAGES (Reorder)"
                )
            ]

        -- 次ページ追加
        , button
            [ class
                (tw
                    [ "w-full py-2.5 text-xs border"
                    , (basecolors theme).borderStrong
                    , (basecolors theme).rounded
                    , (basecolors theme).bg
                    , (basecolors theme).text
                    ]
                )
            , style "font-family" (basecolors theme).fontDeco
            , onClick (CreateNextPage (model.present.currentPageIndex + 1))
            ]
            [ text "+ Next Page" ]

        -- 現在のページ削除（EditModeのとき等、フッターから外した分の受け皿）
        , if not (String.isEmpty currentPageId) then
            button
                [ class "w-full py-2 text-xs border rounded border-red-400/30 text-red-400 hover:bg-red-500/10"
                , onClick (DeletePage currentPageId)
                ]
                [ text "Delete This Page" ]

          else
            text ""
        ]


-- MARK: ファイルメニュー


viewFileMenu : Model -> Html Msg
viewFileMenu model =
    let
        pageId =
            getCurrentPage model.present
                |> Maybe.map .id
                |> Maybe.withDefault "current-page"

        menuId =
            PageExportMenu pageId

        isOpen =
            model.openMenuId == Just menuId
    in
    div [ class "relative text-center" ]
        [ button
            [ class (tw [ "py-2 text-xs font-mono", (basecolors model.colorTheme).accent ])
            , stopClickPropagation (ToggleMenu menuId)
            ]
            [ text "File / Export ▾" ]
        , openDropdown
            isOpen
            Above
            model.colorTheme
            [ ( "Export as TXT", ExportPage "txt" )
            , ( "Export as MD", ExportPage "md" )
            , ( "Import (txt/md)", RequestPageImport )
            ]
        ]


-- MARK: 下部ページカウンター


viewBottomPageControls : Model -> Html Msg
viewBottomPageControls model =
    case getCurrentBook model.present of
        Nothing ->
            text ""

        Just book ->
            let
                current =
                    model.present.currentPageIndex + 1

                total =
                    List.length book.pages
            in
            div [ class "flex items-center justify-center gap-6 py-3 border-t border-gray-500/15" ]
                [ button [ onClick PrevPage, class "p-2", title "Previous Page" ]
                    [ Style.icon Icon.leftpage "w-5 h-5" ]
                , span [ class "font-mono text-sm font-medium" ]
                    [ text (String.fromInt current ++ " / " ++ String.fromInt total) ]
                , button [ onClick NextPage, class "p-2", title "Next Page" ]
                    [ Style.icon Icon.rightpage "w-5 h-5" ]
                ]
