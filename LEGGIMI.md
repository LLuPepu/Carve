# Carve: come installarla da Windows

Serve un iPhone con iOS 26 o successivo.

## 1. Far compilare l'app a GitHub (dal PC)

1. Crea un account gratuito su github.com e un nuovo repository **Public**, chiamato `Carve`. Se vuoi tenerlo privato funziona, ma consuma i minuti gratuiti mensili.
2. Estrai questo zip. Nella pagina del repository scegli **uploading an existing file** e trascina **tutto il contenuto** della cartella `Carve`, compresa la cartella `.github`. Premi **Commit changes**.
3. Apri la scheda **Actions**. Dopo qualche minuto "Crea app" diventa verde: aprila e scarica **Carve** in fondo alla pagina. Dentro lo zip c'è `Carve.ipa`.

Se diventa rossa, apri il passaggio con la X e copia l'errore a Claude.

## 2. Installarla sull'iPhone

1. Installa Sideloadly da sideloadly.io e segui le sue indicazioni per iTunes.
2. Collega l'iPhone col cavo, trascina `Carve.ipa` in Sideloadly, inserisci un Apple ID e premi **Start**. Sideloadly è un programma di terzi: conviene usare un Apple ID secondario.
3. Sull'iPhone: Impostazioni > Privacy e sicurezza > **Modalità sviluppatore**, attivala e riavvia.
4. Impostazioni > Generali > **VPN e gestione dispositivo**, tocca il tuo Apple ID e autorizzalo.

Con un Apple ID gratuito l'app **scade dopo 7 giorni**. Per rinnovarla ripeti il punto 2 con lo stesso Apple ID, **senza cancellare l'app**, altrimenti perdi le giornate salvate.

## 3. Prova a casa, prima della neve

1. Impostazioni > nome delle AirPods > disattiva **Rilevamento automatico dell'orecchio**.
2. Metti una sola AirPod sul lato esterno della gamba, 2-3 cm sotto il ginocchio, in una fascia elastica sotto i pantaloni. Apri **Registra** e tocca **Collega** (o **Controlla**) accanto ad AirPod: deve comparire "Ricevo i movimenti".
3. Lasciala ferma 10 minuti con il telefono bloccato, poi ricontrolla.
4. Fai la calibrazione: gamba dritta, poi inclinata di lato.
5. Fai un giro a piedi o in auto (da passeggero) con la registrazione attiva e lo schermo spento.

## In pista

- Avvia da **Registra**, metti il telefono in una tasca interna, vicino al corpo: il freddo scarica la batteria.
- AirPod nella fascia sotto i pantaloni, non all'esterno dello scarpone: lì prenderebbe neve, urti e gelo. Se la fascia preme o fa male, spostala.
- Se la AirPod si scollega, le curve si contano con l'iPhone e manca solo l'inclinazione.

## Quanto sono precisi i dati

- Discese, dislivello e percorso: GPS e barometro dell'iPhone.
- Curve: ogni cambio di verso della rotazione. Le serpentine strettissime e gli scossoni possono sfuggire o contare in più.
- Inclinazione: è quella della gamba, non dello sci, ed è una stima.
- Punteggio: 0-100 su ritmo, simmetria, inclinazione e forza. Le soglie sono indicative: usalo per confrontare le tue discese fra loro.
- Piste, impianti e rifugi: OpenStreetMap, © OpenStreetMap contributors. La mappa non dice cosa è aperto.
- Percorsi sugli sci: calcolati sulla mappa, senza conoscere chiusure e condizioni. Vale sempre la segnaletica.
- Pendenze, meteo e neve: Open-Meteo. Pendenze smussate, neve stimata.
- Non è un dispositivo di sicurezza e non chiama i soccorsi.

Le giornate restano sul telefono e si importano o esportano in GPX. Per meteo e pendenze l'app invia a Open-Meteo solo le coordinate del luogo che tocchi.
