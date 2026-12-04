module View.MobileFooter exposing (viewMobileFooter)

import Domain.Helper exposing (wheelDecoder)
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (on, onClick)
import Type exposing (..)
import View.Style exposing (..)


viewMobileFooter : Model -> Maybe Book -> Html Msg
viewMobileFooter model maybeBook =
    let
        theme =
            model.colorTheme

        wheelAttrs =
            case maybeBook of
                Just _ ->
                    [ on "wheel" (wheelDecoder PrevPage NextPage) ]

                Nothing ->
                    []
    in
    footer
        (class
            (tw
                [ "flex items-center justify-between gap-1.5 px-2.5 py-2 border-t shrink-0"
                , (basecolors theme).surface
                , (basecolors theme).border
                , (basecolors theme).text
                ]
            )
            :: wheelAttrs
        )
        [ div [ class "flex items-center gap-1.5 shrink-0" ]
            [ button
                [ class (sidebarTriggerStyle theme)
                , onClick (SetMobileOverlay MobileLeftSidebar)
                , title "Open Left Sidebar"
                ]
                [ text "☰ Index" ]
            , case maybeBook of
                Just _ ->
                    button
                        [ class (sidebarTriggerStyle theme)
                        , onClick (CreateNextPage (model.present.currentPageIndex + 1))
                        , title "Add Next Page"
                        ]
                        [ text "+Page" ]

                Nothing ->
                    text ""
            ]

        -- 中央：現在ページ番号
        , case maybeBook of
            Just book ->
                let
                    current =
                        model.present.currentPageIndex + 1

                    total =
                        List.length book.pages
                in
                span
                    [ class (tw [ "font-mono text-xs opacity-75 whitespace-nowrap shrink-0", (basecolors theme).text ]) ]
                    [ text (String.fromInt current ++ " / " ++ String.fromInt total) ]

            Nothing ->
                text ""

        -- 右側：VIEW / EDIT 切り替え ＋ 右サイドバー表示ボタン
        , div [ class "flex items-center gap-1.5 shrink-0" ]
            [ viewModeToggleSegment model
            , button
                [ class (sidebarTriggerStyle theme)
                , onClick (SetMobileOverlay MobileRightSidebar)
                , title "Open Right Sidebar"
                ]
                [ text "⚙ Menu" ]
            ]
        ]


viewModeToggleSegment : Model -> Html Msg
viewModeToggleSegment model =
    let
        theme =
            model.colorTheme
    in
    div
        [ class
            (tw
                [ "flex p-0.5 border bg-black/10"
                , (basecolors theme).borderBtn
                , (basecolors theme).rounded
                ]
            )
        ]
        [ modeButton model ViewMode "VIEW"
        , modeButton model EditMode "EDIT"
        ]


modeButton : Model -> Mode -> String -> Html Msg
modeButton model targetMode label =
    let
        theme =
            model.colorTheme

        isActive =
            model.mode == targetMode

        activeStyle =
            if isActive then
                tw [ (basecolors theme).primary, (basecolors theme).deco, "font-bold opacity-100" ]

            else
                tw [ (basecolors theme).text, "opacity-70 bg-transparent hover:opacity-100" ]
    in
    button
        [ class
            (tw
                [ "px-2 py-1 text-[11px] whitespace-nowrap transition-colors"
                , (basecolors theme).rounded
                , activeStyle
                ]
            )
        , style "font-family" (basecolors theme).fontDeco
        , onClick (ChangeMode targetMode)
        ]
        [ text label ]


sidebarTriggerStyle : ColorTheme -> String
sidebarTriggerStyle theme =
    tw
        [ "px-2 py-1.5 text-xs font-mono font-bold border whitespace-nowrap"
        , (basecolors theme).borderBtn
        , (basecolors theme).rounded
        , (basecolors theme).text
        , "active:scale-95 transition-transform"
        ]