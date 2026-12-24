import Foundation
import ReefCore

// Texts of the server (error messages of the JSON API) in German, Italian and English. Same rules as the ReefCore
// dictionary (`ReefCore/Texts.swift`): ID `area.name`, placeholders `{name}`, fallback English, then the ID.
// Names of water values, ICP elements, devices and product groups are in `Names` (Translation.swift, same ID form).

/// Server text with ID `id` in the language of the request (`Language.current`); hides `ReefCore.T` in this module.
func T(_ id: String, _ values: [String: String] = [:]) -> String {
    localizedText(id, values, in: serverTexts)
}

let serverTexts: [String: (de: String, it: String, en: String)] = [
    // MARK: Shared
    "common.tooManyAttempts": (
        "Zu viele Fehlversuche. Bitte in 15 Minuten erneut versuchen.",
        "Troppi tentativi falliti. Riprovare tra 15 minuti.",
        "Too many failed attempts. Please try again in 15 minutes."),
    "backup.tooSoon": (
        "Du hast gerade erst gesichert. Bitte warte eine Minute.",
        "Hai appena fatto un backup. Aspetta un minuto.",
        "You just made a backup. Please wait a minute."),
    "backup.keepRange": (
        "Die Anzahl muss zwischen {min} und {max} liegen.",
        "Il numero deve essere tra {min} e {max}.",
        "The number must be between {min} and {max}."),
    // MARK: Dosing calculator
    "dosing.unknownAgent": (
        "Unbekanntes Mittel „{agent}“.",
        "Prodotto sconosciuto «{agent}».",
        "Unknown product “{agent}”."),
    // MARK: Salt calculator and salt profiles
    "salt.amountPositive": (
        "Menge und Salz je Liter müssen größer als 0 sein.",
        "Quantità e sale per litro devono essere maggiori di 0.",
        "Amount and salt per litre must be greater than 0."),
    "salt.readingOutOfRange": (
        "Messwert fehlt oder liegt außerhalb 0–50 ‰.",
        "Valore mancante o fuori da 0–50 ‰.",
        "Reading missing or outside 0–50 ‰."),
    "salt.noProfiles": (
        "Keine Salzprofile vorhanden. Bitte zuerst aus AquaCalculator importieren.",
        "Nessun profilo di sale. Importarli prima da AquaCalculator.",
        "No salt profiles. Please import them from AquaCalculator first."),
    "salt.nameMissing": (
        "Name fehlt.",
        "Manca il nome.",
        "Name is missing."),
    "salt.perLiterPositive": (
        "Salz je Liter muss größer als 0 sein.",
        "Il sale per litro deve essere maggiore di 0.",
        "Salt per litre must be greater than 0."),
    "salt.referenceSalinityRange": (
        "Die Bezugssalinität muss zwischen 20 und 45 ‰ liegen.",
        "La salinità di riferimento deve essere tra 20 e 45 ‰.",
        "The reference salinity must be between 20 and 45 ‰."),
    // MARK: Tanks
    "tank.defaultName": (
        "Mein Becken",
        "La mia vasca",
        "My tank"),
    "tank.defaultPartName": (
        "Becken",
        "Vasca",
        "Tank"),
    "dosing.productInUse": (
        "Dieses Produkt steht in der laufenden Dosierung von „{tank}“. Nimm es dort zuerst heraus.",
        "Questo prodotto è nel dosaggio in corso di «{tank}». Toglilo prima da lì.",
        "This product is in the running dosing of “{tank}”. Remove it there first."),
    "dosing.productBaseOfOwn": (
        "Dein eigenes Mittel „{name}“ baut auf diesem Mittel auf. Lösch oder ändere zuerst das eigene Mittel.",
        "Il tuo prodotto «{name}» si basa su questo prodotto. Elimina o modifica prima il tuo prodotto.",
        "Your own additive “{name}” builds on this one. Delete or change your own additive first."),
    "tank.gone": (
        "Dieses Becken gibt es nicht mehr (auf einem anderen Gerät gelöscht). Bitte die Seite neu laden; nichts wurde gespeichert.",
        "Questa vasca non esiste più (eliminata su un altro dispositivo). Ricarica la pagina; non è stato salvato nulla.",
        "This tank no longer exists (deleted on another device). Please reload; nothing was saved."),
    "tank.dissolved": (
        "Dieses Becken ist aufgelöst und nur noch lesbar. Aktiviere es unter Einstellungen → Becken verwalten wieder, um etwas zu ändern.",
        "Questa vasca è dismessa ed è solo in lettura. Riattivala in Impostazioni → Gestione vasche per modificare qualcosa.",
        "This tank is dissolved and read-only. Put it back in use under Settings → Manage tanks to change anything."),
    "tank.nameMissing": (
        "Bitte einen Namen für das Becken eingeben.",
        "Inserire un nome per la vasca.",
        "Please enter a name for the tank."),
    "tank.lastTank": (
        "Das letzte Becken kann nicht gelöscht werden.",
        "L'ultima vasca non può essere eliminata.",
        "The last tank cannot be deleted."),
    // MARK: Import from AquaCalculator
    "setup.homeNetworkOnly": (
        "Die Ersteinrichtung geht nur aus dem Heimnetz, direkt über die Adresse des Servers. Auf einem Server im Internet legst du den Benutzer mit „reefserver user NAME“ an.",
        "La prima configurazione è possibile solo dalla rete di casa, direttamente tramite l'indirizzo del server. Su un server in Internet crei l'utente con „reefserver user NOME“.",
        "The first-time setup only works from the home network, directly through the server's address. On a server on the internet, create the user with “reefserver user NAME”."),
    "setup.alreadyDone": (
        "Der Server ist schon eingerichtet.",
        "Il server è già configurato.",
        "The server is already set up."),
    "setup.userMissing": (
        "Bitte einen Benutzernamen angeben.",
        "Indica un nome utente.",
        "Enter a user name."),
    "setup.passwordTooShort": (
        "Das Passwort braucht mindestens {n} Zeichen.",
        "La password deve avere almeno {n} caratteri.",
        "The password needs at least {n} characters."),
    "setup.addressInvalid": (
        "Die Adresse ist ungültig. Beispiel: 192.168.1.10:8585 bzw. reef.example.com",
        "L'indirizzo non è valido. Esempio: 192.168.1.10:8585 o reef.example.com",
        "The address is not valid. Example: 192.168.1.10:8585 or reef.example.com"),
    "mcp.nameMissing": (
        "Bitte einen Namen für den Schlüssel angeben.",
        "Indica un nome per la chiave.",
        "Enter a name for the key."),
    "import.wrongFile": (
        "Erwartet werden die Dateien aCalc.sqlite, aCalc.sqlite-wal und aCalc.sqlite-shm.",
        "Sono attesi i file aCalc.sqlite, aCalc.sqlite-wal e aCalc.sqlite-shm.",
        "Expected are the files aCalc.sqlite, aCalc.sqlite-wal and aCalc.sqlite-shm."),
    "import.notAquaCalculator": (
        "Die Datei ist keine AquaCalculator-Datenbank (aCalc.sqlite).",
        "Il file non è un database di AquaCalculator (aCalc.sqlite).",
        "The file is not an AquaCalculator database (aCalc.sqlite)."),
    "import.filesMissing": (
        "Die Datei aCalc.sqlite fehlt noch.",
        "Manca ancora il file aCalc.sqlite.",
        "The file aCalc.sqlite is still missing."),
    "import.busy": (
        "Gerade laufen schon mehrere Importe. Versuch es in ein paar Minuten noch einmal.",
        "Sono già in corso diverse importazioni. Riprova tra qualche minuto.",
        "Several imports are already running. Try again in a few minutes."),
    "import.sessionExpired": (
        "Der Import ist abgelaufen. Bitte die Dateien neu auswählen.",
        "L'importazione è scaduta. Selezionare di nuovo i file.",
        "The import has expired. Please select the files again."),
    "import.tankNotFound": (
        "Das Becken gibt es in der AquaCalculator-Datenbank nicht.",
        "La vasca non esiste nel database di AquaCalculator.",
        "The tank does not exist in the AquaCalculator database."),
    // MARK: Sign-in
    "login.wrongCredentials": (
        "Benutzer oder Passwort falsch.",
        "Utente o password errati.",
        "Wrong user name or password."),
    "login.signInRequired": (
        "Bitte anmelden.",
        "Effettuare l'accesso.",
        "Please sign in."),
    // MARK: Settings (password, tank volume)
    "settings.passwordNeedsLogin": (
        "Passwort ändern geht nur angemeldet.",
        "La password si può cambiare solo dopo l'accesso.",
        "The password can only be changed when signed in."),
    "settings.passwordTooShort": (
        "Das neue Passwort braucht mindestens {count} Zeichen.",
        "La nuova password deve avere almeno {count} caratteri.",
        "The new password needs at least {count} characters."),
    "settings.passwordUnchanged": (
        "Das neue Passwort ist gleich dem alten.",
        "La nuova password è uguale a quella vecchia.",
        "The new password is the same as the old one."),
    "settings.currentPasswordWrong": (
        "Das bisherige Passwort stimmt nicht.",
        "La password attuale non è corretta.",
        "The current password is wrong."),
    "settings.totalVolumeZero": (
        "Gesamtvolumen ist 0: bei mindestens einem mitzählenden Beckenteil Volumen oder Maße eintragen.",
        "Il volume totale è 0: inserire volume o misure in almeno una parte della vasca che conta.",
        "Total volume is 0: enter a volume or dimensions for at least one counted tank section."),
    "settings.salinityLimitInvalid": ("Die höchste Änderung der Salinität pro Tag muss größer als 0 sein.", "La variazione massima della salinità al giorno deve essere maggiore di 0.", "The maximum change of salinity per day must be above 0."),
    "settings.recipeAmountInvalid": (
        "Die Mengen des eigenen Balling-Ansatzes müssen größer als 0 sein (Part D ab 0).",
        "Le quantità della tua miscela Balling devono essere maggiori di 0 (Part D da 0).",
        "The amounts of your own Balling batch must be greater than 0 (Part D from 0)."),
    "settings.volumePositive": (
        "Volumen muss größer als 0 sein.",
        "Il volume deve essere maggiore di 0.",
        "Volume must be greater than 0."),
    // MARK: Measurements
    "measurements.enterOneValue": (
        "Mindestens einen Wert oder eine Notiz eintragen.",
        "Inserire almeno un valore o una nota.",
        "Enter at least one value or a note."),
    // MARK: Log of dosing changes (note-only measurements)
    "dosingLog.current": ("Laufende Dosierung:", "Dosaggio in corso:", "Ongoing dosing:"),
    "dosingLog.none": ("keine", "nessuno", "none"),
    "dosingLog.adjusted": ("Laufende Dosierung angepasst (Dosierrechner):", "Dosaggio in corso adattato (calcolatore):", "Ongoing dosing adjusted (dosing calculator):"),
    "dosingLog.changesSince": ("Änderungen seit {date}:", "Modifiche dal {date}:", "Changes since {date}:"),
    "dosingLog.noChangesSince": ("Keine Änderungen seit {date}.", "Nessuna modifica dal {date}.", "No changes since {date}."),
    "dosingLog.changedEntry": ("{name}: {change}", "{name}: {change}", "{name}: {change}"),
    "dosingLog.added": ("{name}: neu, {new}", "{name}: nuovo, {new}", "{name}: new, {new}"),
    "dosingLog.addedProduct": ("{name}: neu", "{name}: nuovo", "{name}: new"),
    "dosingLog.removed": ("{name}: entfernt", "{name}: rimosso", "{name}: removed"),
    "dosingLog.once": ("Einmaldosierung:", "Dosaggio singolo:", "One-off dose:"),
    "saltLog.waterChange": ("Wasserwechsel (Salzrechner):", "Cambio d'acqua (calcolatore del sale):", "Water change (salt calculator):"),
    "saltLog.salinity": ("Salinität angepasst (Salzrechner):", "Salinità regolata (calcolatore del sale):", "Salinity adjusted (salt calculator):"),
    "dosingLog.rhythmDay": ("pro Tag", "al giorno", "per day"),
    "dosingLog.rhythmWeek": ("pro Woche", "a settimana", "per week"),
    "dosingLog.unitDrops": ("Tropfen", "gocce", "drops"),
    "dosingLog.unitScoops": ("Messlöffel", "misurini", "scoops"),
    "dosingLog.unitCapsules": ("Kapseln", "capsule", "capsules"),
    // MARK: ICP analyses
    "icp.samplingDateFormat": (
        "Entnahmedatum im Format JJJJ-MM-TT angeben.",
        "Indicare la data di prelievo nel formato AAAA-MM-GG.",
        "Enter the sampling date as YYYY-MM-DD."),
    "icp.labUnreachable": (
        "Das Labor ist nicht erreichbar ({code}).",
        "Il laboratorio non è raggiungibile ({code}).",
        "The lab cannot be reached ({code})."),
    "icp.invalidLink": (
        "Kein gültiger Freigabelink. Erwartet z. B. https://lab.tropic-marin.com/de/share/analysis/1234567, https://lab.faunamarin.de/de/share/analysis/2345678 oder https://lab.atiaquaristik.com/share/5a6b7c8d9e.",
        "Link di condivisione non valido. Atteso ad es. https://lab.tropic-marin.com/de/share/analysis/1234567, https://lab.faunamarin.de/de/share/analysis/2345678 oppure https://lab.atiaquaristik.com/share/5a6b7c8d9e.",
        "Not a valid share link. Expected e.g. https://lab.tropic-marin.com/de/share/analysis/1234567, https://lab.faunamarin.de/de/share/analysis/2345678 or https://lab.atiaquaristik.com/share/5a6b7c8d9e."),
    "update.notSupported": (
        "In dieser Installation gibt es keine Update-Prüfung: Updates der App bietet Home Assistant selbst an.",
        "In questa installazione non c'è il controllo degli aggiornamenti: gli aggiornamenti dell'app li offre Home Assistant stesso.",
        "This installation has no update check: Home Assistant offers updates of the app itself."),
    "update.tooOften": (
        "Gerade erst geprüft. Versuch es in einer Minute wieder.",
        "Appena controllato. Riprova tra un minuto.",
        "Just checked. Try again in a minute."),
    "update.installNotPossible": (
        "Dieser Server kann sich nicht selbst aktualisieren: Das geht nur bei einer Installation mit install.sh aus dem Release-Archiv und wenn eine neuere Version gefunden wurde.",
        "Questo server non può aggiornarsi da solo: funziona solo con un'installazione fatta con install.sh dall'archivio della release e se è stata trovata una versione più recente.",
        "This server cannot update itself: that works only for an installation made with install.sh from the release archive and when a newer version was found."),
    "update.installRunning": (
        "Ein Update läuft bereits.",
        "Un aggiornamento è già in corso.",
        "An update is already running."),
    "update.downloadFailed": (
        "Das Archiv konnte nicht von GitHub geladen werden. Versuch es später noch einmal.",
        "Non è stato possibile scaricare l'archivio da GitHub. Riprova più tardi.",
        "The archive could not be downloaded from GitHub. Try again later."),
    "update.signatureInvalid": (
        "Die Signatur des Archivs passt nicht: Es wird nicht installiert.",
        "La firma dell'archivio non corrisponde: non viene installato.",
        "The archive's signature does not match: it is not installed."),
    "update.archiveInvalid": (
        "Das Archiv ist nicht vollständig oder enthält nicht die erwartete Version: Es wird nicht installiert.",
        "L'archivio non è completo o non contiene la versione attesa: non viene installato.",
        "The archive is incomplete or does not contain the expected version: it is not installed."),
    "update.startFailed": (
        "Das Update konnte nicht gestartet werden. Die bisherige Version läuft weiter.",
        "Non è stato possibile avviare l'aggiornamento. La versione attuale continua a funzionare.",
        "The update could not be started. The current version keeps running."),
    "icp.linkMeasurementNotFound": (
        "Diese Messung gibt es in diesem Becken nicht.",
        "Questa misurazione non esiste in questa vasca.",
        "This measurement does not exist in this tank."),
    "icp.linkIcpMeasurement": (
        "Diese Messung gehört schon zu einer ICP-Analyse. Wähle eine eigene Messung.",
        "Questa misurazione appartiene già a un'analisi ICP. Scegli una tua misurazione.",
        "This measurement already belongs to an ICP analysis. Choose an own measurement."),
    "icp.atiLoginPage": (
        "Diese ATI-Seite öffnet sich nur mit deiner ATI-Anmeldung. Erzeuge bei der Analyse im ATI-Konto einen Freigabelink (…/share/…) und füge ihn hier ein, oder importiere den CSV-Export der Analyse.",
        "Questa pagina ATI si apre solo con il tuo accesso ATI. Crea un link di condivisione dell'analisi nel tuo account ATI (…/share/…) e incollalo qui, oppure importa l'esportazione CSV dell'analisi.",
        "This ATI page only opens with your ATI login. Create a share link for the analysis in your ATI account (…/share/…) and paste it here, or import the analysis's CSV export."),
    "icp.atiLinkGone": (
        "Unter diesem ATI-Link ist keine Analyse zu finden. Vielleicht wurde der Freigabelink im ATI-Konto gelöscht: Erzeuge dort einen neuen oder importiere den CSV-Export der Analyse.",
        "A questo link ATI non si trova nessuna analisi. Forse il link di condivisione è stato eliminato nell'account ATI: creane uno nuovo lì oppure importa l'esportazione CSV dell'analisi.",
        "No analysis can be found at this ATI link. The share link may have been deleted in the ATI account: create a new one there or import the analysis's CSV export."),
    "icp.atiShareLinkOnly": (
        "Bei ATI geht der Import nicht über die Analysen-ID. Erzeuge bei der Analyse im ATI-Konto einen Freigabelink (https://lab.atiaquaristik.com/share/…) und füge ihn hier ein, oder importiere den CSV-Export der Analyse.",
        "Con ATI l'importazione non funziona tramite l'ID analisi. Crea un link di condivisione dell'analisi nel tuo account ATI (https://lab.atiaquaristik.com/share/…) e incollalo qui, oppure importa l'esportazione CSV dell'analisi.",
        "ATI analyses cannot be imported by analysis ID. Create a share link for the analysis in your ATI account (https://lab.atiaquaristik.com/share/…) and paste it here, or import the analysis's CSV export."),
    "icp.loadFailed": (
        "Die Analyse konnte nicht geladen werden: {error}",
        "Impossibile caricare l'analisi: {error}",
        "The analysis could not be loaded: {error}"),
    "icp.noValuesFound": (
        "Auf der Seite wurden keine Messwerte gefunden. Hat das Labor die Seite umgestellt?",
        "Nella pagina non sono stati trovati valori. Il laboratorio ha modificato la pagina?",
        "No values were found on the page. Has the lab changed its page?"),
    // MARK: Export and import (CSV, Excel, XML, JSON)
    "exchange.colTank": ("Becken", "Vasca", "Tank"),
    "exchange.colTime": ("Datum und Uhrzeit", "Data e ora", "Date and time"),
    "exchange.colDate": ("Datum", "Data", "Date"),
    "exchange.colClock": ("Uhrzeit", "Ora", "Time"),
    "exchange.colNote": ("Notiz", "Nota", "Note"),
    "exchange.colSource": ("Herkunft", "Origine", "Source"),
    "exchange.colLab": ("Labor", "Laboratorio", "Lab"),
    "exchange.colSamplingDate": ("Entnahmedatum", "Data del prelievo", "Sampling date"),
    "exchange.colAnalysisDate": ("Analysedatum", "Data dell'analisi", "Analysis date"),
    "exchange.colNumber": ("Analyse-Nr.", "N. analisi", "Analysis no."),
    "exchange.colSampleId": ("Proben-ID", "ID campione", "Sample ID"),
    "exchange.colLink": ("Link", "Link", "Link"),
    "exchange.notDetectable": ("n. n.", "n.r.", "n.d."),
    "exchange.sheetMeasurements": ("Messungen", "Misurazioni", "Measurements"),
    "exchange.sheetICP": ("ICP-Analysen", "Analisi ICP", "ICP analyses"),
    "exchange.fileMeasurements": ("Messungen", "Misurazioni", "Measurements"),
    "exchange.fileICP": ("ICP-Analysen", "Analisi-ICP", "ICP-analyses"),
    "exchange.fileAll": ("Daten", "Dati", "Data"),
    "exchange.unknownFormat": (
        "Unbekanntes Format. Möglich sind csv, xlsx, xml und json.",
        "Formato sconosciuto. Sono possibili csv, xlsx, xml e json.",
        "Unknown format. Possible are csv, xlsx, xml and json."),
    "exchange.csvOneTable": (
        "Eine CSV-Datei enthält nur eine Tabelle: bitte Messungen oder ICP-Analysen wählen (oder Excel, XML, JSON für beides).",
        "Un file CSV contiene una sola tabella: scegli misurazioni o analisi ICP (oppure Excel, XML, JSON per entrambe).",
        "A CSV file holds only one table: please choose measurements or ICP analyses (or Excel, XML, JSON for both)."),
    "exchange.empty": ("Die Datei ist leer.", "Il file è vuoto.", "The file is empty."),
    "exchange.oldExcel": (
        "Alte Excel-Dateien (.xls) kann ReefVista nicht lesen. Bitte in Excel als .xlsx oder CSV speichern.",
        "ReefVista non può leggere i vecchi file Excel (.xls). Salvali in Excel come .xlsx o CSV.",
        "ReefVista cannot read old Excel files (.xls). Please save them in Excel as .xlsx or CSV."),
    "exchange.numbers": (
        "Numbers-Dateien kann ReefVista nicht lesen. Bitte in Numbers über „Exportieren“ als Excel oder CSV speichern.",
        "ReefVista non può leggere i file Numbers. In Numbers usa «Esporta» come Excel o CSV.",
        "ReefVista cannot read Numbers files. Please use “Export To” Excel or CSV in Numbers."),
    "exchange.noData": (
        "In der Datei wurden keine Messungen oder ICP-Analysen gefunden. Es braucht eine Spalte mit dem Datum und Spalten mit Werten (z. B. Calcium, KH).",
        "Nel file non sono state trovate misurazioni o analisi ICP. Serve una colonna con la data e colonne con i valori (ad es. calcio, KH).",
        "No measurements or ICP analyses were found in the file. It needs a column with the date and columns with values (e.g. calcium, KH)."),
    "exchange.unreadable": (
        "Die Datei konnte nicht gelesen werden ({format}).",
        "Impossibile leggere il file ({format}).",
        "The file could not be read ({format})."),
    "exchange.tooLarge": (
        "Die Datei ist zu groß: höchstens {cells} Zellen und {columns} Spalten. Teile sie auf oder exportiere nur die Werte.",
        "Il file è troppo grande: al massimo {cells} celle e {columns} colonne. Dividilo o esporta solo i valori.",
        "The file is too large: at most {cells} cells and {columns} columns. Split it or export only the values."),
    "exchange.tooManyTanks": (
        "Die Datei nennt mehr als {count} Becken. Prüfe die Spalte mit dem Becken.",
        "Il file indica più di {count} vasche. Controlla la colonna della vasca.",
        "The file names more than {count} tanks. Check the tank column."),
    "exchange.badOptions": ("Ungültige Import-Optionen.", "Opzioni di importazione non valide.", "Invalid import options."),
    "exchange.noDateColumn": (
        "Tabelle „{table}“: keine Spalte mit dem Datum gefunden, Tabelle übersprungen.",
        "Tabella «{table}»: nessuna colonna con la data, tabella saltata.",
        "Table “{table}”: no column with the date found, table skipped."),
    "exchange.monthFirst": (
        "Tabelle „{table}“: Datum als Monat/Tag/Jahr gelesen, wie auf deinem Gerät üblich. Bitte prüfen.",
        "Tabella «{table}»: data letta come mese/giorno/anno, come d'uso sul tuo dispositivo. Controlla.",
        "Table “{table}”: dates read as month/day/year, as usual on your device. Please check."),
    "exchange.dayFirst": (
        "Tabelle „{table}“: Datum als Tag/Monat/Jahr gelesen, wie auf deinem Gerät üblich. Bitte prüfen.",
        "Tabella «{table}»: data letta come giorno/mese/anno, come d'uso sul tuo dispositivo. Controlla.",
        "Table “{table}”: dates read as day/month/year, as usual on your device. Please check."),
    "exchange.analysisDateAsDate": (
        "Tabelle „{table}“: kein Entnahmedatum in der Datei, als Datum der Analyse gilt das Analysedatum.",
        "Tabella «{table}»: nel file manca la data del prelievo, come data dell'analisi vale la data di analisi.",
        "Table “{table}”: the file has no sampling date, the analysis date is used as the date of the analysis."),
    "exchange.rowDate": (
        "Zeile {row}: Datum fehlt oder ist nicht lesbar, Zeile übersprungen.",
        "Riga {row}: data mancante o illeggibile, riga saltata.",
        "Row {row}: date missing or unreadable, row skipped."),
    "exchange.rowNumber": (
        "Zeile {row}: „{value}“ in Spalte „{column}“ ist keine Zahl.",
        "Riga {row}: «{value}» nella colonna «{column}» non è un numero.",
        "Row {row}: “{value}” in column “{column}” is not a number."),
    "exchange.rowEmpty": (
        "Zeile {row}: keine Werte, Zeile übersprungen.",
        "Riga {row}: nessun valore, riga saltata.",
        "Row {row}: no values, row skipped."),
    // MARK: Test editor
    "testEditor.requiredFields": (
        "Name, Hersteller, Wert und mindestens ein Schritt mit Text sind nötig.",
        "Servono nome, produttore, valore e almeno un passaggio con testo.",
        "Name, manufacturer, value and at least one step with text are required."),
    // Calendar over CalDAV (since 2026-12-16)
    "caldav.unauthorized": (
        "Der Kalenderdienst lehnt Benutzer oder Passwort ab. Nimm ein App-Passwort (bei iCloud: appleid.apple.com → App-spezifische Passwörter).",
        "Il servizio di calendario rifiuta utente o password. Usa una password per app (con iCloud: appleid.apple.com → Password specifiche per le app).",
        "The calendar service refuses the user or password. Use an app password (iCloud: appleid.apple.com → App-Specific Passwords)."),
    "caldav.readOnly": (
        "In diesen Kalender darf dein Konto nicht schreiben. Wähle einen anderen.",
        "Il tuo account non può scrivere in questo calendario. Scegline un altro.",
        "Your account may not write to this calendar. Choose another one."),
    "caldav.tooMany": (
        "Es sind schon 200 Termine eingetragen. Entferne zuerst alte unter Einstellungen → Kalender (CalDAV).",
        "Ci sono già 200 appuntamenti. Rimuovi prima quelli vecchi in Impostazioni → Calendario (CalDAV).",
        "There are already 200 entries. Remove old ones first under Settings → Calendar (CalDAV)."),
    "caldav.badAddress": (
        "Die Adresse geht nicht: nur https, http nur im Heimnetz.",
        "L'indirizzo non va bene: solo https, http solo nella rete di casa.",
        "This address does not work: https only, http only in the home network."),
    "caldav.notCalDAV": (
        "Unter dieser Adresse ist kein CalDAV-Kalender zu finden.",
        "A questo indirizzo non si trova nessun calendario CalDAV.",
        "No CalDAV calendar was found at this address."),
    "caldav.failed": (
        "Der Kalenderdienst ist gerade nicht erreichbar. Versuch es später noch einmal.",
        "Il servizio di calendario non è raggiungibile in questo momento. Riprova più tardi.",
        "The calendar service cannot be reached right now. Try again later."),
    "caldav.missing": (
        "Gib Benutzer und Passwort an.",
        "Inserisci utente e password.",
        "Enter the user and password."),
    "caldav.chooseCalendar": (
        "Wähle einen Kalender oder gib einen Namen für einen neuen an.",
        "Scegli un calendario o inserisci un nome per uno nuovo.",
        "Choose a calendar or enter a name for a new one."),
    "caldav.notConnected": (
        "Es ist kein Kalender verbunden.",
        "Nessun calendario collegato.",
        "No calendar is connected."),
    "caldav.badEntry": (
        "Dieser Termin lässt sich nicht eintragen.",
        "Questo appuntamento non si può inserire.",
        "This entry cannot be added."),
]
