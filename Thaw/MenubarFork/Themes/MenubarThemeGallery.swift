//
//  MenubarThemeGallery.swift
//  Project: Thaw
//
//  Copyright (Thaw) © 2026 Toni Förster
//  Licensed under the GNU GPLv3

import Foundation

/// The ready-made themes. The palettes are the published colours of each
/// scheme: Catppuccin Latte and Mocha, Nord, Gruvbox, Tokyo Night Day and
/// Night, Rosé Pine Dawn and Main, Solarized Light and Dark.
nonisolated enum MenubarThemeGallery {
    /// Restores Thaw's own look and plain tiles.
    static let defaultName = "Default"

    static let themes: [MenubarTheme] = [
        MenubarTheme(
            name: defaultName,
            light: tokens(bar: ["#000000"], opacity: 0.2, accent: "#1C1C1E", tile: "#0000001F"),
            dark: tokens(bar: ["#000000"], opacity: 0.2, accent: "#F2F2F7", tile: "#FFFFFF1F")
        ),
        MenubarTheme(
            name: "Catppuccin",
            light: tokens(bar: ["#E6E9EF"], opacity: 0.9, border: "#CCD0DA", accent: "#8839EF", tile: "#CCD0DA", text: "#4C4F69"),
            dark: tokens(bar: ["#1E1E2E"], opacity: 0.9, border: "#313244", accent: "#CBA6F7", tile: "#313244", text: "#CDD6F4")
        ),
        MenubarTheme(
            name: "Nord",
            light: tokens(bar: ["#ECEFF4"], opacity: 0.9, border: "#D8DEE9", accent: "#5E81AC", tile: "#D8DEE9", text: "#2E3440"),
            dark: tokens(bar: ["#2E3440"], opacity: 0.9, border: "#3B4252", accent: "#88C0D0", tile: "#3B4252", text: "#ECEFF4")
        ),
        MenubarTheme(
            name: "Gruvbox",
            light: tokens(bar: ["#FBF1C7"], opacity: 0.9, border: "#EBDBB2", accent: "#D65D0E", tile: "#EBDBB2", text: "#3C3836"),
            dark: tokens(bar: ["#282828"], opacity: 0.9, border: "#3C3836", accent: "#FE8019", tile: "#3C3836", text: "#EBDBB2")
        ),
        MenubarTheme(
            name: "Tokyo Night",
            light: tokens(bar: ["#E1E2E7"], opacity: 0.9, accent: "#2E7DE9", tile: "#C4C8DA", text: "#3760BF"),
            dark: tokens(bar: ["#1A1B26"], opacity: 0.9, accent: "#7AA2F7", tile: "#292E42", text: "#C0CAF5")
        ),
        MenubarTheme(
            name: "Rosé Pine",
            light: tokens(bar: ["#FAF4ED"], opacity: 0.9, accent: "#907AA9", tile: "#F2E9E1", text: "#575279"),
            dark: tokens(bar: ["#191724"], opacity: 0.9, accent: "#C4A7E7", tile: "#26233A", text: "#E0DEF4")
        ),
        MenubarTheme(
            name: "Solarized",
            light: tokens(bar: ["#FDF6E3"], opacity: 0.9, accent: "#268BD2", tile: "#EEE8D5", text: "#657B83"),
            dark: tokens(bar: ["#002B36"], opacity: 0.9, accent: "#268BD2", tile: "#073642", text: "#839496")
        ),
        MenubarTheme(
            name: "Sunset",
            light: tokens(bar: ["#FF7E5F", "#FEB47B"], opacity: 0.55, accent: "#FFFFFF", tile: "#FFFFFF40", text: "#3B1F2B"),
            dark: tokens(bar: ["#6A3093", "#A044FF"], opacity: 0.55, accent: "#FFFFFF", tile: "#FFFFFF33", text: "#FFFFFF")
        ),
        MenubarTheme(
            name: "Clear Glass",
            glass: "liquid",
            light: tokens(bar: ["#FFFFFF"], opacity: 0.15, accent: "#000000CC", tile: "#0000001A"),
            dark: tokens(bar: ["#000000"], opacity: 0.15, accent: "#FFFFFFCC", tile: "#FFFFFF1A")
        ),
    ]

    private static func tokens(
        bar: [String],
        opacity: Double,
        border: String? = nil,
        accent: String,
        tile: String,
        text: String? = nil
    ) -> MenubarThemeTokens {
        MenubarThemeTokens(bar: bar, barOpacity: opacity, border: border, accent: accent, tile: tile, text: text)
    }
}
