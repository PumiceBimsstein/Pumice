module View.MobileLayout exposing (viewLayout)

import File
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (onClick, preventDefaultOn)
import Json.Decode as Decode
import Type exposing (..)
import View.MobileMainArea exposing (viewMainArea)
import View.MobileRightSideBar exposing (viewMobileRightSidebar)
import View.SideBar exposing (sidebarArea)
import View.Style exposing (..)


viewLayout : Model -> Html Msg
viewLayout model =
    let
        isLeftOpen =
            model.mobileOverlay == MobileLeftSidebar

        isRightOpen =
            model.mobileOverlay == MobileRightSidebar

        hasOverlay =
            model.mobileOverlay /= NoOverlay
    in
    div
        [ class (layoutContainer model.colorTheme)
        , style "font-family" (basecolors model.colorTheme).fontMono
        , preventDefaultOn "dragover" (Decode.succeed ( NoOp, True ))
        , preventDefaultOn "drop" dropDecoder
        ]
        [ -- 1. メインエリア（常に表示）
          viewMainArea model

        -- 2. 外をタッチしたときに閉じるための暗幕オーバーレイ
        , div
            [ class (backdropClass hasOverlay)
            , onClick (SetMobileOverlay NoOverlay)
            ]
            []

        -- 3. 左サイドバー（既存の sidebarArea を再利用し、上に重ねる）
        , div [ class (leftDrawerClass model.colorTheme isLeftOpen) ]
            [ sidebarArea model ]

        -- 4. モバイル用右サイドバー（ボタン化された新規UIを上に重ねる）
        , div [ class (rightDrawerClass model.colorTheme isRightOpen) ]
            [ viewMobileRightSidebar model ]
        ]


layoutContainer : ColorTheme -> String
layoutContainer theme =
    tw
        [ "relative"
        , "w-screen"
        , "h-[100dvh]" -- スマホのアドレスバーを考慮した高さ
        , "overflow-hidden"
        , (basecolors theme).bg
        ]


backdropClass : Bool -> String
backdropClass isVisible =
    tw
        [ "fixed inset-0 z-40 bg-black/45"
        , "transition-opacity duration-250 ease-out"
        , if isVisible then
            "opacity-100 pointer-events-auto"

          else
            "opacity-0 pointer-events-none"
        ]


leftDrawerClass : ColorTheme -> Bool -> String
leftDrawerClass theme isOpen =
    tw
        [ "fixed top-0 left-0 z-50 h-full w-[82%] max-w-[300px]"
        , "shadow-2xl transition-transform duration-250 ease-out"
        , (basecolors theme).surface
        , if isOpen then
            "translate-x-0 pointer-events-auto"

          else
            "-translate-x-full pointer-events-none"
        ]


rightDrawerClass : ColorTheme -> Bool -> String
rightDrawerClass theme isOpen =
    tw
        [ "fixed top-0 right-0 z-50 h-full w-[82%] max-w-[300px]"
        , "shadow-2xl transition-transform duration-250 ease-out"
        , (basecolors theme).surface
        , if isOpen then
            "translate-x-0 pointer-events-auto"

          else
            "translate-x-full pointer-events-none"
        ]


dropDecoder : Decode.Decoder ( Msg, Bool )
dropDecoder =
    Decode.at [ "dataTransfer", "files" ] (Decode.list File.decoder)
        |> Decode.map (\files -> ( FilesDropped files, True ))
