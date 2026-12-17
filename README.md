# Wieszak na iPhone

Natywna aplikacja **SwiftUI** przenosząca desktopowy Wieszak (Python/FastAPI + SQLite + webowe UI) na iPhone'a. Kod źródłowy projektu Xcode jest generowany przez [XcodeGen](https://github.com/yonaskolb/XcodeGen) z pliku `project.yml`, a buildy (.ipa + testy + zrzuty z symulatora) wykonuje GitHub Actions na runnerze `macos-15` z Xcode 16.4.

## Zrzuty ekranu

| Dzisiaj | Polowania | Finanse |
|---|---|---|
| ![Dzisiaj](docs/screenshots/today.png) | ![Polowania](docs/screenshots/hunts.png) | ![Finanse](docs/screenshots/finance.png) |

| Szkice | Ulubione | Szczegóły rzeczy |
|---|---|---|
| ![Szkice](docs/screenshots/drafts.png) | ![Ulubione](docs/screenshots/favourites.png) | ![Szczegóły](docs/screenshots/item-detail.png) |

## Co jest w aplikacji

| Zakładka | Co robi |
|---|---|
| **Dzisiaj** | Radar rzeczy z Vinted i OLX: siatka 2-kolumnowa, dni (Dzisiaj / Wczoraj / data), plakietka „Nowe”, serce, cena z Ochroną Kupującego, wysyłka „od”, marka/rozmiar/kraj. Filtry: Wszystko/Vinted/OLX, Nowe, Zapisane, „Przeczytane · N”, sortowanie (Najnowsze, Cena rosnąco/malejąco, Najstarsze), szukanie, „Pokaż więcej”, pasek statusu na żywo. |
| **Polowania** | Lista polowań z chipami, statusem, licznikiem trafień, włącznikiem, „Sprawdź teraz”, edycją i usuwaniem. Tryby szybkości (Szybko 2 s/10 s, Normalnie 5 s/30 s, Oszczędnie 10 s/60 s). Dodawanie polowania przez wklejenie linku Vinted/OLX: automatyczne rozpoznanie platformy, podgląd filtrów, nazwa, ustawienia app (cena maks./min., rozmiary, słowa wymagane/wykluczone, stany, kraje). |
| **Ulubione** | Rzeczy zapisane sercem — trzymane poza oknem 400 i nigdy nie usuwane. |
| **Finanse** | Wydatki, sprzedaż, zysk netto, ROI, stan magazynu, wykres 6 miesięcy (Swift Charts). Dodawanie zakupów i sprzedaży, zestawy z proporcjonalnym podziałem wysyłki i opłaty, łączenie sprzedaży z zakupem (podpowiedzi po nazwie), rozłączanie, usuwanie. |
| **Szkice** | Zdjęcia z biblioteki → szkic z tytułem, ceną, marką, rozmiarem, kolorem, stanem, opisem i tagami. Bez klucza Gemini powstaje szkic z szablonu; z kluczem — analiza zdjęcia przez Gemini. Kopiowanie tytułu/opisu, „Odśwież opis”, oznaczanie „Wystawione”, usuwanie. |
| **Dziennik** | Wpisy z polowań i aplikacji, filtry źródła i poziomu, wyszukiwanie, czyszczenie. |
| **Ustawienia** | Szybkość, historia (7–180 dni), filtr krajów sprzedawców, klucz i model Gemini, powiadomienia, eksport znalezisk do CSV, dziennik, informacje o aplikacji. |

### Czego (świadomie) nie ma w wersji na iPhone

- **Logowania do Vinted** — brak skrzynki Wiadomości/ofert, synchronizacji serc z konta i importu zamówień z Vinted (wszystko to wymaga zalogowanej sesji Vinted).
- **Auto-wystawiania (Playwright)** i panelu sprzedaży — automatyzacja formularza Vinted nie przenosi się 1:1 na iOS; szkice służą do ręcznego wklejenia treści na Vinted.
- **Ciągłego monitorowania w tle** — iOS nie pozwala sprawdzać stron co 2 sekundy w tle. Gdy aplikacja jest otwarta, radar działa jak w desktopie (interwały z polowań). Po przejściu do tła aplikacja planuje `BGAppRefreshTask` (system decyduje, kiedy go wykona — zwykle nie częściej niż co kilkanaście/kilkadziesiąt minut) i wysyła wtedy powiadomienie o nowych rzeczach.

## Instalacja na iPhonie (Windows + darmowe Apple ID)

Build z GitHub Actions to **niepodpisany plik IPA**. Na iPhonie zainstalujesz go przez **Sideloadly** (albo AltStore):

1. Pobierz plik `Wieszak-unsigned.ipa`:
   - z zakładki **Actions** → ostatni zielony przebieg `iOS` → artefakt `Wieszak-unsigned-ipa`, albo
   - z folderu `dist/` w tym repozytorium (jeśli został tam wgrany).
2. Na Windowsie zainstaluj **iTunes** (ze strony Apple lub ze Sklepu Microsoft) oraz **Sideloadly** (https://sideloadly.io).
3. Podłącz iPhone'a kablem, odblokuj telefon i zaufaj komputerowi.
4. W Sideloadly wybierz plik `.ipa`, wpisz swoje **Apple ID** i kliknij **Start**. Aplikacja zostanie podpisana Twoim darmowym kontem i zainstalowana.
5. Na iPhonie: **Ustawienia → Ogólne → VPN i zarządzanie urządzeniami** → zaufaj swojemu Apple ID.
6. Darmowe konto Apple pozwala na instalację aplikacji na **7 dni** — po tym czasie odśwież ją w Sideloadly (te same kroki, dane aplikacji zostają). Płatne konto Apple Developer ($99/rok) znosi limit 7 dni i pozwala użyć TestFlight/ad-hoc.

Wymagania: iPhone z **iOS 17** lub nowszym. Aplikacja jest tylko dla iPhone'a (portret).

## Jak to działa pod maską

- **Vinted**: `URLSession` z własną pulą ciasteczek — bootstrap przez stronę główną (`access_token_web`), katalog przez `api.vinted.pl/svc-catalogue/items`, ceny wysyłki przez `pricing/.../services` (z fallbackiem na stronę rzeczy), kraj sprzedawcy przez `/api/v2/users/{id}`. Gramatyka linków i tłumaczenie filtrów na `attribute_ids[...]` przeniesione 1:1 z `app/vinted.py`.
- **OLX**: Cloudflare przepuszcza tylko prawdziwą przeglądarkę, więc zapytania do `/api/v1/offers/` wykonuje ukryty `WKWebView` załadowany z `olx.pl` (to samo origin, ciasteczka i TLS co Safari).
- **Baza**: lokalna SQLite (`wieszak.db` w Application Support) — te same tabele i logika co `app/store.py`: polowania, rzeczy (okno 400, ulubione poza oknem), dziennik, szkice, finanse, cache krajów/wysyłki.
- **Filtry i treści**: `Filters.swift` (cena z ochroną, słowa, rozmiary, stany, kraje), `ContentEngine.swift` (tagi 45–55, tytuł do 100 znaków, szablon opisu, heurystyki szkiców), `HuntLogic.swift` (linki Vinted/OLX, chipy, opcje polowań).
- **Powiadomienia**: `UNUserNotificationCenter` + `BGAppRefreshTask` (`pl.wieszak.app.refresh`, earliest 15 min).
- **Bez zewnętrznych zależności SPM** — tylko systemowe frameworki (SwiftUI, UIKit, WebKit, Charts, PhotosUI, BackgroundTasks, SQLite3).

## Struktura projektu

```
project.yml                     ← projekt Xcode (XcodeGen)
Wieszak/
  App/       WieszakApp.swift, AppModel.swift, DemoData.swift
  Models/    Models.swift, Formatters.swift, HuntLogic.swift, Filters.swift, ContentEngine.swift
  Services/  Database.swift, WieszakStore.swift, VintedClient.swift, OlxClient.swift,
             GeminiClient.swift, ImageCache.swift, NotificationManager.swift
  Views/     TodayView, ItemTile, ItemDetailView, HuntsView, FavouritesView,
             FinanceView, DraftsView, LogsView, SettingsView, RootView, Theme
  Resources/ Assets.xcassets (AppIcon, AccentColor)
WieszakTests/WieszakTests.swift  ← testy jednostkowe (parsery, filtry, baza, finanse, model)
tools/       make_icon.py, ci_pick_sim.py
.github/workflows/ios.yml       ← testy → archiwum IPA → zrzuty z symulatora → artefakty
```

## Development

Na Macu z Xcode:

```bash
brew install xcodegen
xcodegen generate
open Wieszak.xcodeproj
```

albo z terminala:

```bash
xcodebuild test -project Wieszak.xcodeproj -scheme Wieszak \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

Każdy push na `main` uruchamia workflow `iOS`, który:
1. generuje projekt przez XcodeGen,
2. uruchamia testy jednostkowe na symulatorze iPhone 16 (iOS 18.5),
3. buduje niepodpisany `.ipa` (`xcodebuild archive` + `Payload/` → zip),
4. uruchamia aplikację w symulatorze w trybie demo (`-wieszakDemo 1 -wieszakScreen <ekran>`) i zapisuje zrzuty ekranu wszystkich zakładek.

## Kredyty

- Projekt oparty o zasady **unslop** — Damir Sokolovsky, CC BY 4.0: https://github.com/heydamir/unslop
- Inspiracja **apple-design** — bowen31337: https://github.com/bowen31337/apple-design
- Gramatyka filtrów Vinted inspirowana **vinted-bot** (MIT): https://github.com/jasp-nerd/vinted-bot

Vinted i OLX są znakami ich właścicieli. Automatyczne czytanie serwisów może być sprzeczne z ich regulaminem — używaj rozsądnie i na własne ryzyko.
