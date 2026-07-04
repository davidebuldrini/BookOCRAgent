# BookOCR Agent

App macOS menu bar per OCR automatico di libri multi-colonna con voltapagina.

## Requisiti

- macOS 14.0 (Sonoma) o superiore
- Xcode 15+
- Permessi: **Registrazione schermo** (all'avvio) e **Accessibilità** (al primo Avvia)

## Build

```bash
# Con XcodeGen (consigliato)
brew install xcodegen
cd ~/Documents/BookOCRAgent
xcodegen generate
xcodebuild -scheme BookOCRAgent -configuration Debug build

# Oppure apri BookOCRAgent.xcodeproj in Xcode
open BookOCRAgent.xcodeproj
```

## Utilizzo

1. **Primo avvio** — se manca la Registrazione schermo, compare una guida per abilitarla in Impostazioni (come WordLasso)
2. Porta in primo piano l'app lettore (es. Kindle, Preview, Books)
3. C'è già una selezione OCR di default: passa il mouse sul pannello controlli o sulla regione per mostrarla e, se serve, spostala o ridimensionala
4. **Opzioni...** — tasto voltapagina e attesa post-voltapagina
5. Clicca **Avvia** — al primo utilizzo chiede **Accessibilità** per il voltapagina automatico
6. **Stop** — interrompe il loop

## Output

File Markdown in `~/Documents/BookOCR/` con il testo riconosciuto nella selezione OCR.

## Permessi

### Registrazione schermo (all'avvio)

BookOCR verifica il permesso tramite ScreenCaptureKit. Se non è attivo, mostra una finestra con:
- **Apri Impostazioni di Sistema** → Privacy e sicurezza › Registrazione schermo
- **Ho abilitato – Verifica** per ricontrollare

Puoi riaprire la guida da **Permessi schermo...** nel menu.

### Accessibilità (al primo Avvia)

Necessaria per inviare il tasto di voltapagina. Viene richiesta solo quando clicchi **Avvia**, non all'avvio dell'app.

In Impostazioni di Sistema verifica:
- Privacy e sicurezza → Registrazione schermo → BookOCRAgent
- Privacy e sicurezza → Accessibilità → BookOCRAgent

Riavvia l'app dopo aver concesso i permessi manualmente in Impostazioni.

## Firma e notarizzazione (distribuzione personale)

```bash
codesign --force --deep --sign "Developer ID Application: YOUR NAME" \
  --entitlements BookOCRAgent/BookOCRAgent.entitlements \
  build/Release/BookOCRAgent.app

xcrun notarytool submit BookOCRAgent.zip --keychain-profile "notary" --wait
xcrun stapler staple BookOCRAgent.app
```
