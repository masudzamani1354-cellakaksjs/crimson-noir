# Crimson Noir — Multi-theme & Dark-mode spec (from user, 2026-12-22)

Categories (3 tabs in picker):
- «عادی» (normal): «Crimson Noir», the existing brand theme (Crimson #E65B66, Obsidian #0B0B0F, Graphite #24242B, Champagne Gold #D6B87A, Pearl #F4F1EA; turquoise audio; copy-all pearl, copy-section salmon). Dark = current; design a matching light variant. DEFAULT.
- «ویژه» (special): themes 1–13 below.
- «مینیمال/معمولی» (regular/minimal): themes 14–17 below.

## 1. Tokens
`ThemePalette { id, nameFa, category, light: ThemeTokens, dark: ThemeTokens, spectrum? }`
ThemeTokens keys: primary, secondary, accent, background, surface, textPrimary, textSecondary, border, buttonText, gradientStart, gradientEnd (+ app semantic tokens derived: success, error, warning, audio, copyAll, copySection, candidate, chip, navBar, etc. — derive harmoniously per theme, keep AA contrast).
- surface: given (for cards). border: derived same-family from background & textPrimary (e.g. blend textPrimary into background ~12–16%).
- textSecondary = textPrimary at ~70% opacity.
- gradientStart = primary, gradientEnd = secondary (except rainbow → full spectrum).
- buttonText auto dark/light for WCAG AA on primary (and on secondary/accent buttons too).
- NO hard-coded hex in components, screens or animations.
- WCAG AA for text on buttons and cards in every theme × light/dark (test it).

## 2. Themes
Special:
1. miku «Miku» L: p #39C5BB s #1E8E8A a #E0284F bg #F3FAF9 sf #FFFFFF t #1D222B | D: p #39C5BB s #FF5C93 a #F43F5E bg #11161C sf #1A222B t #EAF4F3
2. trans «Trans» L: p #5BCEFA s #F5A9B8 a #2E7DA6 bg #F5F9FC sf #FFFFFF t #222B3A | D: p #5BCEFA s #F5A9B8 a #E58DA1 bg #141923 sf #1D2533 t #F4F7FA
3. komi «Komi» L: p #1E2A47 s #463B6E a #C13549 bg #F7F6FA sf #FFFFFF t #1C1B29 | D: p #9F8FD1 s #2B3B63 a #E05266 bg #12111D sf #1C1B2C t #EFEFF6
4. yuno «Yuno» L: p #F06292 s #222436 a #9B0F26 bg #FFF5F8 sf #FFFFFF t #221921 | D: p #F48FB1 s #D81B60 a #E11D48 bg #140F16 sf #211824 t #FCEEF3
5. sunny «Sunny» L: p #F59E0B s #3A86FF a #FFD166 bg #FFFDF4 sf #FFFFFF t #3F2E10 | D: p #FBBF24 s #60A5FA a #FB8500 bg #17150F sf #242016 t #FDF6E3
6. autumn «Autumn» L: p #D35400 s #4A5D23 a #9B2226 bg #F7F1E8 sf #FFFCF7 t #3B271F | D: p #E07A38 s #E9A825 a #B83B32 bg #18120E sf #251C16 t #F3E7DA
7. santoor «Santoor» L: p #6B3E26 s #C49A45 a #7F1D2D bg #F5EFE4 sf #FCF9F2 t #2E1B10 | D: p #D4AF37 s #9E6B43 a #B83A4E bg #16100C sf #241A13 t #EFE5D5
8. manga «Manga» L: p #141414 s #595959 a #D62828 bg #F2EFE9 sf #FFFFFF t #111111 | D: p #F0ECE4 s #8C8C8C a #EF4444 bg #101010 sf #1C1C1C t #F5F3EF
9. yakumo «Yakumo» L: p #6D28D9 s #252A3D a #C81E3A bg #F6F5FA sf #FFFFFF t #181520 | D: p #9F7AEA s #D4A843 a #E11D48 bg #12101A sf #1E1A2A t #F2EFF9
10. rainbow «Rainbow» spectrum [#E63946,#F77F00,#FCBF49,#2A9D8F,#3A86FF,#8338EC] L: p #3A86FF s #2A9D8F a #E63946 bg #F8F9FC sf #FFFFFF t #1F2430 | D: p #60A5FA s #FBBF24 a #A78BFA bg #111318 sf #1B1F27 t #F4F6FA
11. zurkhaneh «Zurkhaneh» L: p #178D9B s #8F2D23 a #C07A3E bg #F4ECDD sf #FFFBF4 t #2C1E16 (dome detail #1D3C78) | D: p #2BB0BF s #C07A3E a #D14A3B bg #14100E sf #211A16 t #F2E8D8
12. vangogh «Van Gogh» L: p #1D3E78 s #74A5D1 a #EAB308 bg #F1F5FA sf #FFFFFF t #132247 | D: p #F2C94C s #325288 a #74A5D1 bg #0E172A sf #172542 t #F4F6FC
13. davinci «Da Vinci» L: p #5A5D41 s #8C583A a #B89048 bg #F2ECE1 sf #FAF6EE t #2F2016 | D: p #C9A45C s #6D7150 a #A66E4E bg #17130E sf #241E16 t #ECE3D2
Regular/minimal:
14. ocean «Ocean» L: p #2563EB s #0EA5E9 a #0F172A bg #F5F8FC sf #FFFFFF t #0F172A | D: p #60A5FA s #38BDF8 a #93C5FD bg #0F172A sf #1E293B t #F1F5F9
15. sage «Sage» L: p #4E6E58 s #8DA399 a #C07A5B bg #F6F8F6 sf #FFFFFF t #202C23 | D: p #86AB90 s #526B59 a #D49576 bg #121713 sf #1C241E t #EBF0EC
16. lavender «Lavender» L: p #7364A0 s #A799C8 a #5B8FB9 bg #F8F6FB sf #FFFFFF t #262033 | D: p #B2A4DE s #6D5D9B a #7BAED6 bg #14121B sf #201D2B t #F1EEF8
17. sand «Sand» L: p #7D6B5D s #B8A89A a #A67C52 bg #F7F5F2 sf #FFFFFF t #26221F | D: p #C5B2A1 s #8D7B68 a #D4A373 bg #161412 sf #23201C t #F2EEEA

## 3. Graphics & animation follow the active theme
From splash/opening animation and onboarding through every screen: animations, loaders, charts, SVGs, ripple/glow, vector (Lottie/Canvas/CustomPainter) take colours from primary/secondary/accent. USER ADDITION: the in-app logo (CN1) and opening graphic are recoloured to the active theme too (keep shape; burgundy→primary, outline→textPrimary/contrast, background→background). The Android launcher icon stays the fixed CN1 (can't change dynamically safely) unless adaptive themed icon is trivial. Rainbow: progress bars, active borders, main animations use the smooth spectrum gradient. No lag: precompute palettes, use AnimatedTheme/ThemeData.lerp, RepaintBoundary, no rebuild storms; respect reduce-motion.

## 4. First-launch theme picker
If `hasSelectedTheme` not in SharedPreferences: after splash, before home, show theme picker. Tabs/sections: عادی / ویژه / مینیمال. Each card: name + three circles (primary, secondary, accent). Independent Dark Mode switch at top, applies instantly to all. «شروع» saves themeId + darkMode; next launches open directly with that theme (splash already themed — load prefs before first frame).

## 5. Live Telegram-like preview
Top of picker (and in Settings): interactive mockup: header bar, sample card with title (textPrimary) and subtitle (textSecondary), primary button, secondary/outlined button, small accent badge/tag, small animated progress bar. Tapping a theme or toggling dark mode animates the preview (and ideally whole screen) smoothly, 250–350 ms, no flicker.

## 6. Settings
«تنظیمات ← ظاهر و تم»: same picker + preview + dark switch. Hot-swap live across the whole app and all open pages, no restart.

## 7. Names (user correction, 2026-12-22)
Theme names shown to the user are in English and laid out LTR inside the RTL UI: Crimson Noir (the normal/default
brand theme), Miku, Trans, Komi, Yuno, Sunny, Autumn, Santoor, Manga, Yakumo, Rainbow, Zurkhaneh, Van Gogh,
Da Vinci, Ocean, Sage, Lavender, Sand. Everything else in the picker (tab labels عادی / ویژه / مینیمال, «شروع»,
the dark-mode label) stays Persian.
