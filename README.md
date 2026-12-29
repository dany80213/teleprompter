<img src="docs/logo.png" alt="Logo di Teleprompter" width="120">

# Teleprompter per iPad

App nativa in SwiftUI per far scorrere un testo a schermo intero mentre parli, con un modo semplice per farselo mandare da altri, senza che debbano installare niente.

<img src="docs/app.png" alt="Il teleprompter a schermo intero" width="480">

## Cosa fa

- **Scorrimento** con velocità in parole al minuto: non cambia se ingrandisci il testo.
- **Aspetto**: font, dimensione, grassetto, allineamento, interlinea, margini e colori.
- **Lettura**: conto alla rovescia, guida di lettura, specchio orizzontale e verticale, tastiera esterna.
- **Importazione** di Word (.docx), PDF, RTF e testo.

## Ricevere un testo

| Modo | Serve internet | Come |
|---|---|---|
| Codice QR o link | Sì | L'altra persona apre una pagina web, incolla il testo o sceglie un file |
| AirDrop | No | Da iPhone, iPad e Mac vicini |
| Codice QR sulla stessa rete | No | Quando manca internet, con Wi-Fi o hotspot in comune |

I testi inviati via internet sono cifrati nel browser di chi li manda. La chiave sta nella parte del link dopo `#`, che non arriva al server. Ogni link dura 24 ore, poi il servizio cancella tutto. Sulla stessa rete, invece, l'invio passa in HTTP non cifrato.

## Compilare l'app

Servono Xcode, un iPad (o il simulatore) con iPadOS 17 o successivo e [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
cp Config.example.xcconfig Config.xcconfig
```

Compila i valori in `Config.xcconfig`, poi:

```bash
xcodegen generate
```

```bash
open Teleprompter.xcodeproj
```

Con un account Apple gratuito l'app smette di aprirsi dopo 7 giorni e va reinstallata.

## Servizio per ricevere via internet (facoltativo)

È un Cloudflare Worker con un Durable Object. Dalla cartella `Servizio`:

```bash
npx wrangler deploy
```

```bash
npx wrangler secret put APP_KEY
```

Come `APP_KEY` usa una stringa lunga e casuale. Riportala in `RELAY_APP_KEY`, e metti in `RELAY_HOST` l'indirizzo del Worker senza `https://`. La chiave finisce dentro l'app compilata: non distribuire la tua build a chi non deve usare il tuo servizio.
