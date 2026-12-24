import Foundation

// Texts of ReefCore (messages, agent, product and chemical names) in German, Italian and English.
// Key: short ID `area.name`; `T("dosing.spreadOverDays", ["days": …])` picks the current language (see `Language`).
// Placeholders `{name}` are filled with already formatted values. An empty translation falls back to English,
// an unknown ID shows the ID itself. Italian and English were machine-translated (not checked by native speakers).

let kernelTexts: [String: (de: String, it: String, en: String)] = [
    // MARK: Shared
    "common.ballingA": (
        "Balling Part A (Calcium)",
        "Balling Part A (calcio)",
        "Balling Part A (calcium)"),
    "common.ballingC": (
        "Balling Part C (Magnesium)",
        "Balling Part C (magnesio)",
        "Balling Part C (magnesium)"),
    "common.ballingD": (
        "Balling Part D (NaCl-freies Salz)",
        "Balling Part D (sale senza NaCl)",
        "Balling Part D (NaCl-free salt)"),
    "common.naclFreeSalt": (
        "NaCl-freies Salz",
        "sale senza NaCl",
        "NaCl-free salt"),
    "mix.ballingDLikeA": (
        "Part D gibst du in gleicher Menge wie Part A, laut H.-W. Balling. Es gleicht die übrigen Meersalz-Ionen aus und hebt Ca, Mg und KH nicht.",
        "Part D si dosa nella stessa quantità di Part A, secondo H.-W. Balling. Compensa gli altri ioni del sale marino e non aumenta Ca, Mg e KH.",
        "Dose Part D in the same amount as Part A, according to H.-W. Balling. It makes up the other sea-salt ions and does not raise Ca, Mg or KH."),
    "mix.ballingDAboveBalling": (
        "Part D: {amount} g/l NaCl-freies Salz ist mehr als in Ballings Ansatz ({balling} g/l). Wie viel sich löst, nennt kein Hersteller; je nach Salz kann sich Bodensatz bilden (Kalk oder Gips, wenn es Calcium enthält).",
        "Part D: {amount} g/l di sale senza NaCl sono più che nella ricetta di Balling ({balling} g/l). Nessun produttore indica quanto se ne scioglie; a seconda del sale può formarsi un deposito (calcare o gesso, se contiene calcio).",
        "Part D: {amount} g/l of NaCl-free salt is more than in Balling's batch ({balling} g/l). No manufacturer states how much dissolves; depending on the salt, sediment can form (lime or gypsum if it contains calcium)."),
    "balling.partDOptional": (
        "Auf Part D (NaCl-freies Salz) kannst du verzichten – diese Variante ist als „Balling-Light“ bekannt. Dann gleicht nur der Wasserwechsel das Kochsalz aus, das sich anreichert: Empfohlen sind {advised} % des Bruttoinhalts pro Woche, dein Wasserwechsel sind {percent} % des wirksamen Volumens pro Woche. Miss dann die Salinität regelmäßig.",
        "Puoi fare a meno di Part D (sale senza NaCl): questa variante è nota come “Balling-Light”. Allora solo il cambio d'acqua compensa il cloruro di sodio che si accumula: si consiglia il {advised} % del volume lordo a settimana, il tuo cambio d'acqua è il {percent} % del volume effettivo a settimana. In tal caso misura regolarmente la salinità.",
        "You can leave out Part D (NaCl-free salt) – this variant is known as “Balling-Light”. Then only the water change evens out the table salt that builds up: {advised}% of the gross volume per week is advised, your water change is {percent}% of the effective volume per week. Then check the salinity regularly."),
    "balling.partDOptionalNone": (
        "Auf Part D (NaCl-freies Salz) kannst du verzichten – diese Variante ist als „Balling-Light“ bekannt. Dann gleicht nur der Wasserwechsel das Kochsalz aus, das sich anreichert: Empfohlen sind {advised} % des Bruttoinhalts pro Woche. Miss dann die Salinität regelmäßig.",
        "Puoi fare a meno di Part D (sale senza NaCl): questa variante è nota come “Balling-Light”. Allora solo il cambio d'acqua compensa il cloruro di sodio che si accumula: si consiglia il {advised} % del volume lordo a settimana. In tal caso misura regolarmente la salinità.",
        "You can leave out Part D (NaCl-free salt) – this variant is known as “Balling-Light”. Then only the water change evens out the table salt that builds up: {advised}% of the gross volume per week is advised. Then check the salinity regularly."),
    "balling.waterChangeLow": (
        "Ohne NaCl-freies Salz („Balling-Light“) gleicht nur der Wasserwechsel das Kochsalz aus, das sich anreichert. Dein Wasserwechsel: {percent} % des wirksamen Volumens pro Woche – empfohlen sind {advised} % des Bruttoinhalts pro Woche. Wechsle mehr Wasser und miss die Salinität regelmäßig.",
        "Senza Part D (sale senza NaCl, “Balling-Light”) solo il cambio d'acqua compensa il cloruro di sodio che si accumula. Il tuo cambio d'acqua: {percent} % del volume effettivo a settimana – si consiglia il {advised} % del volume lordo a settimana. Cambia più acqua e misura regolarmente la salinità.",
        "Without NaCl-free salt (“Balling-Light”), only the water change evens out the table salt that builds up. Your water change: {percent}% of the effective volume per week – {advised}% of the gross volume per week is advised. Change more water and check the salinity regularly."),
    "balling.waterChangeOk": (
        "Ohne NaCl-freies Salz („Balling-Light“) gleicht der Wasserwechsel das Kochsalz aus, das sich anreichert. Dein Wasserwechsel: {percent} % des wirksamen Volumens pro Woche; empfohlen sind {advised} % des Bruttoinhalts pro Woche. Miss die Salinität regelmäßig.",
        "Senza Part D (sale senza NaCl, “Balling-Light”) il cambio d'acqua compensa il cloruro di sodio che si accumula. Il tuo cambio d'acqua: {percent} % del volume effettivo a settimana; si consiglia il {advised} % del volume lordo a settimana. Misura regolarmente la salinità.",
        "Without NaCl-free salt (“Balling-Light”), the water change evens out the table salt that builds up. Your water change: {percent}% of the effective volume per week; {advised}% of the gross volume per week is advised. Check the salinity regularly."),
    "balling.waterChangeNone": (
        "Ohne NaCl-freies Salz („Balling-Light“) gleicht nur der Wasserwechsel das Kochsalz aus, das sich anreichert; empfohlen sind {advised} % des Bruttoinhalts pro Woche. Trag deinen Wasserwechsel unter Einstellungen → Wasserwechsel ein.",
        "Senza Part D (sale senza NaCl, “Balling-Light”) solo il cambio d'acqua compensa il cloruro di sodio che si accumula; si consiglia il {advised} % del volume lordo a settimana. Inserisci il tuo cambio d'acqua in Impostazioni → Cambio d'acqua.",
        "Without NaCl-free salt (“Balling-Light”), only the water change evens out the table salt that builds up; {advised}% of the gross volume per week is advised. Enter your water change under Settings → Water change."),
    "mix.withoutPartD": (
        "Ohne Part D (NaCl-freies Salz, „Balling-Light“) gleicht nur der Wasserwechsel das Kochsalz aus, das sich anreichert. Miss die Salinität regelmäßig.",
        "Senza Part D (sale senza NaCl, “Balling-Light”) solo il cambio d'acqua compensa il cloruro di sodio che si accumula. Misura regolarmente la salinità.",
        "Without Part D (NaCl-free salt, “Balling-Light”), only the water change evens out the table salt that builds up. Check the salinity regularly."),
    "mix.overSolubility": (
        "{part}: zu konzentriert – bei 20 °C etwa {percent} % der Löslichkeit. Das Salz löst sich nicht vollständig; setze weniger Gramm je Liter an.",
        "{part}: troppo concentrata – a 20 °C circa il {percent} % della solubilità. Il sale non si scioglie del tutto; prepara meno grammi per litro.",
        "{part}: too concentrated – at 20 °C about {percent} % of the solubility. The salt does not dissolve completely; use fewer grams per litre."),
    "mix.roomTemperature": (
        "Bei Zimmertemperatur lagern und benutzen, um Ausfällungen und Kristallisationen zu vermeiden.",
        "Conservare e usare a temperatura ambiente per evitare precipitazioni e cristallizzazioni.",
        "Store and use at room temperature to avoid precipitation and crystallisation."),
    "common.ballingB": (
        "Balling Part B (KH)",
        "Balling Part B (KH)",
        "Balling Part B (alkalinity)"),
    // MARK: Water parameters
    "parameter.calcium": (
        "Calcium",
        "Calcio",
        "Calcium"),
    "parameter.magnesium": (
        "Magnesium",
        "Magnesio",
        "Magnesium"),
    // MARK: Dosing units
    "unit.scoops": (
        "Messlöffel",
        "misurini",
        "scoops"),
    // MARK: Pure chemicals
    "chemical.calciumChlorideDihydrate": (
        "Calciumchlorid-Dihydrat (CaCl₂·2H₂O)",
        "Cloruro di calcio diidrato (CaCl₂·2H₂O)",
        "Calcium chloride dihydrate (CaCl₂·2H₂O)"),
    "chemical.sodiumBicarbonate": (
        "Natriumhydrogencarbonat (NaHCO₃)",
        "Bicarbonato di sodio (NaHCO₃)",
        "Sodium bicarbonate (NaHCO₃)"),
    "chemical.sodiumCarbonate": (
        "Natriumcarbonat (Na₂CO₃)",
        "Carbonato di sodio (Na₂CO₃)",
        "Sodium carbonate (Na₂CO₃)"),
    "chemical.magnesiumChlorideHexahydrate": (
        "Magnesiumchlorid-Hexahydrat (MgCl₂·6H₂O)",
        "Cloruro di magnesio esaidrato (MgCl₂·6H₂O)",
        "Magnesium chloride hexahydrate (MgCl₂·6H₂O)"),
    "chemical.magnesiumSulfateHeptahydrate": (
        "Magnesiumsulfat-Heptahydrat (MgSO₄·7H₂O)",
        "Solfato di magnesio eptaidrato (MgSO₄·7H₂O)",
        "Magnesium sulfate heptahydrate (MgSO₄·7H₂O)"),
    // MARK: Dosing agents (catalog)
    "agent.mgMix": (
        "Mg-Mischung (MgCl₂ + MgSO₄)",
        "Miscela Mg (MgCl₂ + MgSO₄)",
        "Mg mix (MgCl₂ + MgSO₄)"),
    "agent.ballingSolutions": (
        "Balling-Methode",
        "Metodo Balling",
        "Balling method"),
    "agent.pureChemicals": (
        "Reine Chemikalien",
        "Sostanze chimiche pure",
        "Pure chemicals"),
    // MARK: Products (hints)
    "product.dissolveBeforeDosing": (
        "Vor dem Dosieren vollständig in Osmosewasser lösen.",
        "Sciogliere completamente in acqua osmotica prima di dosare.",
        "Dissolve completely in RO water before dosing."),
    "product.mgMixRatio": (
        "Mg-Mischung MgCl₂·6H₂O : MgSO₄·7H₂O",
        "Miscela Mg MgCl₂·6H₂O : MgSO₄·7H₂O",
        "Mg mix MgCl₂·6H₂O : MgSO₄·7H₂O"),
    // MARK: Dosing calculator
    "dosing.noAdditionNeeded": (
        "Keine Zugabe nötig: Der Wert liegt auf oder über dem Ziel.",
        "Nessuna aggiunta necessaria: il valore è pari o superiore all'obiettivo.",
        "No addition needed: the value is at or above the target."),
    "dosing.inGrams": (
        "In Gramm gerechnet (zum Abwiegen): 1 Messlöffel ≈ {grams} g. Die Wirkung je Messlöffel bleibt die Angabe des Herstellers.",
        "Calcolato in grammi (da pesare): 1 misurino ≈ {grams} g. L'effetto per misurino resta il dato del produttore.",
        "Calculated in grams (for weighing): 1 scoop ≈ {grams} g. The effect per scoop stays the manufacturer's statement."),
    "dosing.roundedToWholeUnits": (
        "Auf ganze {unit} gerundet: {total} statt {exact}. {parameter} steigt damit um {rise} statt {planned} {parameterUnit} auf etwa {value} {parameterUnit}.",
        "Arrotondato a {unit} interi: {total} invece di {exact}. {parameter} sale così di {rise} invece di {planned} {parameterUnit}, a circa {value} {parameterUnit}.",
        "Rounded to whole {unit}: {total} instead of {exact}. {parameter} therefore rises by {rise} instead of {planned} {parameterUnit} to about {value} {parameterUnit}."),
    "dosing.roundedDailyToWholeUnits": (
        "Auf ganze {unit} gerundet: {amount} statt {exact} pro Tag. {parameter} ändert sich damit um {change} {parameterUnit} pro Tag.",
        "Arrotondato a {unit} interi: {amount} invece di {exact} al giorno. {parameter} varia così di {change} {parameterUnit} al giorno.",
        "Rounded to whole {unit}: {amount} instead of {exact} per day. {parameter} therefore changes by {change} {parameterUnit} per day."),
    "dosing.belowHalfUnit": (
        "Nötig wären nur {exact} {unit}, weniger als die Hälfte: keine Zugabe.",
        "Servirebbero solo {exact} {unit}, meno della metà: nessuna aggiunta.",
        "Only {exact} {unit} would be needed, less than half: no addition."),
    "dosing.stepAboveLimit": ("Schon ein Dosierschritt ({step} {unit}) liegt über der Tageshöchstmenge von {max} {unit} für dieses Becken.", "Già un passo di dosaggio ({step} {unit}) supera la dose massima giornaliera di {max} {unit} per questa vasca.", "Even one dosing step ({step} {unit}) is above the daily maximum of {max} {unit} for this tank."),
    "dosing.wholeUnitAboveLimit": (
        "Schon eine ganze Einheit liegt über der Tageshöchstmenge von {max} {unit} für dieses Becken.",
        "Già un'unità intera supera la dose massima giornaliera di {max} {unit} per questa vasca.",
        "Even one whole unit is above the daily maximum of {max} {unit} for this tank."),
    "dosing.spreadOverDays": (
        "Auf {days} Tage verteilen, höchstens {max} {unit} pro Tag.",
        "Distribuire su {days} giorni, al massimo {max} {unit} al giorno.",
        "Spread over {days} days, at most {max} {unit} per day."),
    "dosing.inAdditionToDaily": (
        "Zusätzlich zur laufenden Tagesmenge von {amount} {unit}.",
        "In aggiunta alla dose giornaliera attuale di {amount} {unit}.",
        "In addition to the current daily dose of {amount} {unit}."),
    "dosing.targetAboveRange": (
        "Ziel über deinem Zielbereich (bis {max} {unit}).",
        "Obiettivo oltre il tuo intervallo obiettivo (fino a {max} {unit}).",
        "Target above your target range (up to {max} {unit})."),
    "dosing.mgTargetTooHigh": (
        "Ziel über 1.600 mg/l Mg: vermeiden, empfindliche Tiere können reagieren.",
        "Obiettivo oltre 1.600 mg/l Mg: da evitare, gli animali sensibili possono reagire.",
        "Target above 1,600 mg/l Mg: avoid, sensitive animals may react."),
    "dosing.risingMoreThanDose": (
        "Der Wert steigt stärker, als die Dosis erklärt: Messungen oder Wasserwechsel prüfen.",
        "Il valore sale più di quanto spieghi la dose: controllare le misurazioni o i cambi d'acqua.",
        "The value is rising more than the dose explains: check the measurements or water changes."),
    "dosing.aboveManufacturerLimit": (
        "Über der Herstellergrenze von {limit} {unit} pro Tag; auf das Maximum begrenzt. Den Rest anders ausgleichen (z. B. Balling).",
        "Oltre il limite del produttore di {limit} {unit} al giorno; limitato al massimo. Compensare il resto in altro modo (ad es. Balling).",
        "Above the manufacturer's limit of {limit} {unit} per day; capped at the maximum. Make up the rest another way (e.g. Balling)."),
    "dosing.largeChange": (
        "Große Änderung: in Wochenschritten von ca. {step} {unit} anpassen.",
        "Grande variazione: adeguare a passi settimanali di circa {step} {unit}.",
        "Large change: adjust in weekly steps of about {step} {unit}."),
    "dosing.withinWeeklyStep": (
        "Änderung innerhalb eines Wochenschritts.",
        "Variazione entro un passo settimanale.",
        "Change within one weekly step."),
    "dosing.targetReachedIn": (
        "Ziel in ca. {days} Tagen erreicht, danach zurück auf die Erhaltungsmenge.",
        "Obiettivo raggiunto in circa {days} giorni, poi tornare alla dose di mantenimento.",
        "Target reached in about {days} days, then return to the maintenance dose."),
    "dosing.checkTankVolume": (
        "Beckenvolumen in den Einstellungen prüfen.",
        "Controllare il volume della vasca nelle impostazioni.",
        "Check the tank volume in the settings."),
    "dosing.noEffectOn": (
        "Dieses Mittel wirkt nicht auf {parameter}.",
        "Questo prodotto non agisce su {parameter}.",
        "This product does not affect {parameter}."),
    "dosing.enterDays": (
        "Tage zwischen den Messungen eingeben.",
        "Inserire i giorni tra le misurazioni.",
        "Enter the days between the measurements."),
    "dosing.limitInvalid": (
        "Die Tagesgrenze für {parameter} muss größer als 0 sein (Einstellungen → Höchster Anstieg je Tag).",
        "Il limite giornaliero per {parameter} deve essere maggiore di 0 (Impostazioni → Aumento massimo al giorno).",
        "The daily limit for {parameter} must be above 0 (Settings → Maximum rise per day)."),
    "dosing.lastDayLess": (
        "Am letzten Tag nur noch {amount} {unit}.",
        "L'ultimo giorno solo {amount} {unit}.",
        "On the last day only {amount} {unit}."),
    "dosing.riseLimitedPerDay": (
        "Begrenzt auf die Tagesgrenze: {parameter} steigt höchstens um {limit} {unit} pro Tag; das Ziel wird dadurch später erreicht.",
        "Limitato al limite giornaliero: {parameter} aumenta al massimo di {limit} {unit} al giorno; l'obiettivo viene quindi raggiunto più tardi.",
        "Limited to the daily limit: {parameter} rises by at most {limit} {unit} per day, so the target is reached later."),
    "dosing.limitExhausted": (
        "Die laufende Tagesmenge schöpft die Herstellergrenze bereits aus: keine zusätzliche Korrektur mit diesem Mittel.",
        "La dose giornaliera attuale esaurisce già il limite del produttore: nessuna correzione aggiuntiva con questo prodotto.",
        "The current daily dose already reaches the manufacturer's limit: no additional correction with this product."),
    // MARK: AquaCalculator dosing profiles
    "profile.fromAquaCalculator": (
        "Profil aus AquaCalculator, Lösung „{solution}“: {content} je ml. Keine Herstellergrenze hinterlegt: es gelten die Tages-Richtwerte.",
        "Profilo da AquaCalculator, soluzione «{solution}»: {content} per ml. Nessun limite del produttore registrato: valgono i valori indicativi giornalieri.",
        "Profile from AquaCalculator, solution “{solution}”: {content} per ml. No manufacturer limit stored: the daily guide values apply."),
    "profile.fromManufacturer": (
        "Herstellerangabe, Komponente „{solution}“: {content} je {unit}. Die Tageshöchstmenge des Herstellers gilt.",
        "Dato del produttore, componente «{solution}»: {content} per {unit}. Vale la dose massima giornaliera del produttore.",
        "Manufacturer statement, component “{solution}”: {content} per {unit}. The manufacturer's daily maximum applies."),
    "profile.fromManufacturerNoLimit": (
        "Herstellerangabe, Komponente „{solution}“: {content} je {unit}. Der Hersteller nennt keine Tageshöchstmenge: es gelten die Tages-Richtwerte.",
        "Dato del produttore, componente «{solution}»: {content} per {unit}. Il produttore non indica una dose massima giornaliera: valgono i valori indicativi giornalieri.",
        "Manufacturer statement, component “{solution}”: {content} per {unit}. The manufacturer states no daily maximum: the daily guide values apply."),
    "profile.checkLabel": (
        "Mit dem Etikett prüfen: {note}.",
        "Verificare con l'etichetta: {note}.",
        "Check against the label: {note}."),
    "profile.notBalanced": (
        "Ca- und KH-Lösung sind nicht 1 : 1 abgestimmt ({ratio} : 1); die Mengen je Lösung werden getrennt gerechnet.",
        "Le soluzioni Ca e KH non sono bilanciate 1 : 1 ({ratio} : 1); le quantità per soluzione vengono calcolate separatamente.",
        "The Ca and alkalinity solutions are not balanced 1 : 1 ({ratio} : 1); the amounts per solution are calculated separately."),
    "profile.markedOutdated": (
        "In AquaCalculator als veraltet markiert.",
        "Contrassegnato come obsoleto in AquaCalculator.",
        "Marked as outdated in AquaCalculator."),
    "profile.solutionLetter": (
        "Lösung {letter}",
        "Soluzione {letter}",
        "Solution {letter}"),
    "profile.dilutedCalcium": (
        "Calcium-Lösung mit nur {concentration} g/l",
        "soluzione di calcio con soli {concentration} g/l",
        "calcium solution with only {concentration} g/l"),
    "profile.dilutedMagnesium": (
        "Magnesium-Lösung mit nur {concentration} g/l",
        "soluzione di magnesio con soli {concentration} g/l",
        "magnesium solution with only {concentration} g/l"),
    "profile.dilutedAlkalinity": (
        "KH-Lösung mit nur {concentration} g/l",
        "soluzione KH con soli {concentration} g/l",
        "alkalinity solution with only {concentration} g/l"),
    "profile.nameSaysCarbonate": (
        "Name nennt Na₂CO₃, hinterlegt ist NaHCO₃",
        "il nome indica Na₂CO₃, ma è registrato NaHCO₃",
        "the name says Na₂CO₃, but NaHCO₃ is stored"),
    // MARK: Salt calculator and salt profiles
    "salt.mixConcentrated": (
        "Im Mischbehälter {salinity} ‰, also deutlich konzentrierter als das fertige Wasser. Einige Hersteller empfehlen, das Salz in der vollen Wassermenge anzusetzen; in einem konzentrierten Ansatz kann Calciumcarbonat ausfallen.",
        "Nel contenitore di miscelazione {salinity} ‰, quindi molto più concentrata dell'acqua finita. Alcuni produttori consigliano di sciogliere il sale nell'intera quantità d'acqua; in una miscela concentrata può precipitare carbonato di calcio.",
        "{salinity} ‰ in the mixing container, much more concentrated than the finished water. Some manufacturers recommend adding the salt to the full amount of water; in a concentrated mix calcium carbonate can precipitate."),
    "salt.mixTooConcentrated": (
        "Im Mischbehälter {salinity} ‰: viel zu konzentriert. Ansatzmenge erhöhen.",
        "Nel contenitore di miscelazione {salinity} ‰: decisamente troppo concentrata. Aumenta la quantità da preparare.",
        "{salinity} ‰ in the mixing container: far too concentrated. Increase the batch volume."),
    "salt.mixTooConcentratedOver50": (
        "Im Mischbehälter über 50 ‰: viel zu konzentriert. Ansatzmenge erhöhen.",
        "Nel contenitore di miscelazione oltre 50 ‰: decisamente troppo concentrata. Aumenta la quantità da preparare.",
        "Over 50 ‰ in the mixing container: far too concentrated. Increase the batch volume."),
    "salt.adjustNeedsVolume": (
        "Zum Anpassen der Salinität braucht es die Salinität im Becken und ein Beckenvolumen größer als die Wechselmenge; gerechnet wird ohne Anpassung.",
        "Per regolare la salinità servono la salinità in vasca e un volume della vasca maggiore della quantità del cambio; il calcolo è senza regolazione.",
        "Adjusting the salinity needs the tank's salinity and a tank volume larger than the change volume; calculated without adjusting."),
    "salt.adjustLimited": (
        "Höchstens {max} ‰ Änderung je Tag: dieser Wasserwechsel bringt das Becken auf {aim} ‰, den Rest der nächste Wechsel oder die Korrektur.",
        "Al massimo {max} ‰ di variazione al giorno: questo cambio porta la vasca a {aim} ‰, il resto il cambio successivo o la correzione.",
        "At most {max} ‰ change per day: this water change brings the tank to {aim} ‰, the rest the next change or the correction."),
    "salt.adjustRoOnly": (
        "Auch mit reinem Osmosewasser kommt das Becken nur auf {after} ‰ statt {aim} ‰; für mehr eine größere Wechselmenge wählen.",
        "Anche con sola acqua osmotica la vasca arriva solo a {after} ‰ invece di {aim} ‰; per di più scegli un cambio più grande.",
        "Even with RO water only the tank reaches just {after} ‰ instead of {aim} ‰; choose a larger change volume for more."),
    "salt.adjustTooFar": (
        "Mit dieser Wechselmenge kommt das Becken nur auf {after} ‰ statt {aim} ‰, ohne das Frischwasser zu konzentriert anzusetzen; für mehr eine größere Wechselmenge wählen.",
        "Con questo cambio la vasca arriva solo a {after} ‰ invece di {aim} ‰ senza preparare l'acqua nuova troppo concentrata; per di più scegli un cambio più grande.",
        "With this change volume the tank reaches just {after} ‰ instead of {aim} ‰ without mixing the fresh water too concentrated; choose a larger change volume for more."),
    "salt.batchLargerThanChange": (
        "Die Ansatzmenge ({batch}) ist größer als die Wechselmenge ({liters}), das ergibt keinen Sinn. Gerechnet wird mit der Wechselmenge.",
        "La quantità da preparare ({batch}) è maggiore di quella del cambio ({liters}), non ha senso. Il calcolo usa la quantità del cambio.",
        "The batch volume ({batch}) is larger than the change volume ({liters}), which makes no sense. The calculation uses the change volume."),
    "salt.topUpWater": (
        "{liters} Osmosewasser kommen über die Nachfüllung dazu.",
        "{liters} di acqua osmotica arrivano tramite il rabbocco.",
        "{liters} of RO water are added via the top-up."),
    "salt.checkInputs": (
        "Berechnung nicht möglich: Volumen, gemessene Salinität, Salz je Liter und höchste Änderung pro Tag müssen größer als 0 sein.",
        "Calcolo non possibile: volume, salinità misurata, sale per litro e variazione massima al giorno devono essere maggiori di 0.",
        "Calculation not possible: volume, measured salinity, salt per liter and maximum change per day must be above 0."),
    "salt.onTarget": (
        "Salinität im Ziel, keine Korrektur nötig.",
        "Salinità nell'obiettivo, nessuna correzione necessaria.",
        "Salinity on target, no correction needed."),
    "salt.spreadOverDays": (
        "Auf {days} Tage verteilen (höchstens {max} ‰ pro Tag).",
        "Distribuire su {days} giorni (al massimo {max} ‰ al giorno).",
        "Spread over {days} days (at most {max} ‰ per day)."),
    "salt.dissolveFirst": (
        "Salz zuerst in etwas Beckenwasser vollständig lösen, nie trocken ins Becken.",
        "Sciogliere prima completamente il sale in un po' d'acqua della vasca, mai a secco in vasca.",
        "First dissolve the salt completely in some tank water, never add it dry to the tank."),
    "salt.replaceWithRoWater": (
        "Beckenwasser entnehmen und durch Osmosewasser ersetzen; senkt Ca, Mg und KH im selben Verhältnis.",
        "Prelevare acqua della vasca e sostituirla con acqua osmotica; abbassa Ca, Mg e KH nella stessa proporzione.",
        "Remove tank water and replace it with RO water; lowers Ca, Mg and alkalinity in the same proportion."),
    // MARK: Dosing products and forms (since 2026-11-27)
    "form.solution": (
        "Lösung (fertig)",
        "Soluzione (pronta)",
        "Solution (ready-made)"),
    "form.powderMixed": (
        "Lösung aus Pulver",
        "Soluzione da polvere",
        "Solution from powder"),
    "form.powderDirect": (
        "Pulver direkt",
        "Polvere diretta",
        "Powder directly"),
    "product.ballingClassic": (
        "Balling – eigener Ansatz",
        "Balling – preparazione propria",
        "Balling – own recipe"),
    "form.ballingABCD": (
        "Lösung A, B, C, D",
        "Soluzione A, B, C, D",
        "Solution A, B, C, D"),
    "form.ballingABC": (
        "Lösung A, B, C",
        "Soluzione A, B, C",
        "Solution A, B, C"),
    "form.ballingPowder": (
        "Pulver direkt (A, B, C)",
        "Polvere diretta (A, B, C)",
        "Powder directly (A, B, C)"),
    "additive.groupRaise": ("Nitrat und Phosphat erhöhen", "Aumentare nitrato e fosfato", "Raise nitrate and phosphate"),
    "additive.groupLower": ("Phosphat binden", "Legare il fosfato", "Bind phosphate"),
    "additive.groupCarbon": ("Kohlenstoffquellen und Bakterien", "Fonti di carbonio e batteri", "Carbon sources and bacteria"),
    "additive.groupTrace": ("Spurenelemente", "Oligoelementi", "Trace elements"),
    "additive.groupAdsorber": ("Phosphat-Adsorber", "Adsorbitori di fosfato", "Phosphate adsorbers"),
    "additive.groupOwn": ("Eigene Mittel", "Prodotti propri", "Own additives"),
    "additive.basedOn": ("Eigenes Mittel, wirkt wie {name} mit {strength} % Stärke.", "Prodotto proprio, agisce come {name} con il {strength} % di concentrazione.", "Own additive, acts like {name} at {strength} % strength."),
    "additive.noEffect": ("Für diesen Wert nennt der Hersteller keine Wirkung je Einheit.", "Per questo valore il produttore non indica un effetto per unità.", "The manufacturer states no effect per unit for this value."),
    "additive.alreadyAbove": ("Der Wert liegt schon am oder über dem Ziel: dieses Mittel erhöht nur.", "Il valore è già pari o superiore all'obiettivo: questo prodotto aumenta soltanto.", "The value is already at or above the target: this product only raises it."),
    "additive.alreadyBelow": ("Der Wert liegt schon am oder unter dem Ziel: dieses Mittel senkt nur.", "Il valore è già pari o inferiore all'obiettivo: questo prodotto riduce soltanto.", "The value is already at or below the target: this product only lowers it."),
    "additive.noLimit": ("Der Hersteller nennt keine Tageshöchstmenge: die Menge in kleinen Schritten über mehrere Tage geben und nachmessen.", "Il produttore non indica una quantità massima giornaliera: dosare a piccoli passi su più giorni e rimisurare.", "The manufacturer states no daily maximum: add the amount in small steps over several days and test again."),
    "additive.belowHalfUnit": ("Weniger als ein halber Tropfen ({exact}): keine Zugabe.", "Meno di mezza goccia ({exact}): nessuna aggiunta.", "Less than half a drop ({exact}): no addition."),
    "additive.dailyLimit": ("Höchstens {amount} {unit} pro Tag für dein Becken (Herstellerangabe).", "Al massimo {amount} {unit} al giorno per la tua vasca (indicazione del produttore).", "At most {amount} {unit} per day for your tank (manufacturer)."),
    "additive.cappedAtDailyLimit": ("Rechnerisch wären es {amount} {unit}; begrenzt auf die Höchstmenge des Herstellers von {max} {unit}.", "Dal calcolo risulterebbero {amount} {unit}; limitato alla dose massima del produttore di {max} {unit}.", "The calculation gives {amount} {unit}; limited to the manufacturer's maximum of {max} {unit}."),
    "additive.belowOneStep": ("Für dein Becken wären es nur {amount} {unit}, weniger als sich mit deinem Dosierschritt oder dieser Portion dosieren lässt.", "Per la tua vasca sarebbero solo {amount} {unit}, meno di quanto si possa dosare con il tuo passo di dosaggio o con questa porzione.", "Your tank would need only {amount} {unit}, less than your dosing step or this portion can dose."),
    "mix.tinyAmount": ("Mengen unter 1 g wiegt eine Küchenwaage nicht genau: Feinwaage verwenden oder eine größere Menge ansetzen.", "Quantità sotto 1 g non si pesano con precisione su una bilancia da cucina: usa una bilancia di precisione o prepara una quantità maggiore.", "A kitchen scale cannot weigh amounts below 1 g exactly: use a precision scale or prepare a larger batch."),
    "unit.drops": ("Tropfen", "gocce", "drops"),
    "additive.formAdsorber": ("Filtermaterial", "Materiale filtrante", "Filter material"),
    "additive.enterCurrentDose": ("Es gilt „{when}“: bisherige Menge eintragen, dann rechnet der Rechner die neue Menge.", "Vale «{when}»: inserire la dose attuale, poi il calcolatore calcola la nuova quantità.", "“{when}” applies: enter the current amount and the calculator works out the new amount."),
    "category.caKhMg": ("Calcium, KH, Magnesium", "Calcio, KH, magnesio", "Calcium, KH, magnesium"),
    "mix.scoops": ("(≈ {n} Messlöffel)", "(≈ {n} misurini)", "(≈ {n} scoops)"),
    "mix.stepSeparate": ("Jeden Teil in einem eigenen, sauberen Behälter ansetzen.", "Preparare ogni parte in un contenitore pulito separato.", "Prepare each part in its own clean container."),
    "mix.stepFillSolution": ("Etwa {water} Osmosewasser in den Behälter geben.", "Versare circa {water} di acqua osmotica nel contenitore.", "Pour about {water} of RO water into the container."),
    "mix.stepFillUp": ("Mit Osmosewasser auf {volume} auffüllen und gut mischen.", "Rabboccare con acqua osmotica fino a {volume} e mescolare bene.", "Top up with RO water to {volume} and mix well."),
    "mix.stepMeasureWater": ("{volume} Osmosewasser abmessen und in den Behälter geben.", "Misurare {volume} di acqua osmotica e versarla nel contenitore.", "Measure {volume} of RO water into the container."),
    "mix.stepAddPowder": ("Das Pulver nach und nach zugeben: {list}.", "Aggiungere la polvere poco alla volta: {list}.", "Add the powder a little at a time: {list}."),
    "mix.stepAddPowderLead": ("Das Pulver nach und nach zugeben:", "Aggiungere la polvere poco alla volta:", "Add the powder a little at a time:"),
    "mix.stepAddLiquidsLead": ("Die flüssigen Zusätze zugeben:", "Aggiungere gli additivi liquidi:", "Add the liquid additives:"),
    "mix.stepPourLiquidsLead": ("Die Zutaten in den Behälter geben:", "Versare gli ingredienti nel contenitore:", "Pour the ingredients into the container:"),
    "mix.stepDissolve": ("Rühren oder schütteln, bis alles gelöst ist.", "Mescolare o agitare finché tutto è sciolto.", "Stir or shake until everything has dissolved."),
    "mix.stepAddLiquids": ("Die flüssigen Zusätze zugeben: {list}.", "Aggiungere gli additivi liquidi: {list}.", "Add the liquid additives: {list}."),
    "mix.stepMixWater": ("Gut mischen; die fertige Lösung ist etwas mehr als das Wasser.", "Mescolare bene; la soluzione finita è un po' più dell'acqua.", "Mix well; the finished solution is a little more than the water."),
    "mix.stepPartWaterStart": ("{name}: etwa {water} Osmosewasser in den Behälter geben.", "{name}: versare circa {water} di acqua osmotica nel contenitore.", "{name}: pour about {water} of RO water into the container."),
    "mix.stepPartMeasure": ("{name}: {volume} Osmosewasser abmessen und in den Behälter geben.", "{name}: misurare {volume} di acqua osmotica e versarla nel contenitore.", "{name}: measure {volume} of RO water into the container."),
    "mix.stepPartFillUp": ("{name}: mit Osmosewasser auf {volume} auffüllen und gut mischen.", "{name}: rabboccare con acqua osmotica fino a {volume} e mescolare bene.", "{name}: top up with RO water to {volume} and mix well."),
    "mix.stepPourLiquids": ("Die Zutaten in den Behälter geben: {list}.", "Versare gli ingredienti nel contenitore: {list}.", "Pour the ingredients into the container: {list}."),
    "mix.stepMixOnly": ("Behälter verschließen und gut mischen; kein Wasser zugeben.", "Chiudere il contenitore e mescolare bene; non aggiungere acqua.", "Close the container and mix well; do not add water."),
    "additive.aboveMax": ("{amount} {unit} liegt über der Höchstmenge des Herstellers ({max} {unit}).", "{amount} {unit} supera la dose massima del produttore ({max} {unit}).", "{amount} {unit} is above the manufacturer's maximum ({max} {unit})."),
    "additive.aboveDailyLimit": ("{amount} {unit} pro Tag liegt über der Tageshöchstmenge des Herstellers ({max} {unit}).", "{amount} {unit} al giorno supera la dose massima giornaliera del produttore ({max} {unit}).", "{amount} {unit} per day is above the manufacturer's daily maximum ({max} {unit})."),
    "additive.enterCalcium": ("Für die Menge die Calciumzugabe pro Tag angeben.", "Per la dose indicare il calcio aggiunto al giorno.", "Enter the calcium added per day for the amount."),
    "mix.waterLine": ("{amount} Osmosewasser (zum Auffüllen)", "{amount} di acqua osmotica (per rabboccare)", "{amount} RO water (to top up)"),
    "mix.stepFillUpWater": ("Mit Osmosewasser auf {volume} auffüllen (etwa {water}) und gut mischen.", "Rabboccare con acqua osmotica fino a {volume} (circa {water}) e mescolare bene.", "Top up with RO water to {volume} (about {water}) and mix well."),
    "mix.weaker": ("Mit diesem Gehalt passen die Zutaten nicht in die Menge: Die Lösung ist nur etwa {percent} % so stark wie geplant. Der Dosierrechner rechnet damit.", "Con questo titolo gli ingredienti non entrano nel volume: la soluzione è forte solo circa il {percent} % del previsto. Il calcolatore ne tiene conto.", "With this content the ingredients do not fit into the volume: the solution is only about {percent} % as strong as planned. The dosing calculator uses that."),
    "additive.recipeSuggestion": ("Rezeptvorschlag zum Selbstansetzen, kein Verkaufsprodukt.", "Proposta di ricetta da preparare da sé, non un prodotto in vendita.", "Recipe suggestion to make yourself, not a product for sale."),
    "mix.keyDissolve": ("lösen", "sciogliere", "dissolve"),
    "mix.keyMix": ("mischen", "mescolare", "mix"),
    "mix.keyLabel": ("Etikett", "etichetta", "label"),
    "mix.stepLabel": ("Behälter mit Inhalt und Datum beschriften.", "Etichettare il contenitore con contenuto e data.", "Label the container with its contents and the date."),
    "recipe.chemicalSolution": (
        "Eigene Lösung: {grams} g {formula} in Osmosewasser lösen und auf 1 l auffüllen. 1 ml je 100 l ≈ {rise}. Konzentration änderbar.",
        "Soluzione propria: sciogliere {grams} g di {formula} in acqua osmotica e portare a 1 l. 1 ml per 100 l ≈ {rise}. Concentrazione modificabile.",
        "Own solution: dissolve {grams} g {formula} in RO water and top up to 1 l. 1 ml per 100 l ≈ {rise}. Concentration can be changed."),
    "recipe.ballingPowder": (
        "Pulver direkt, jeden Teil nach seinem eigenen Verbrauch: Part A CaCl₂·2H₂O, Part B {salt}, Part C Mg-Mischung MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}. Ohne NaCl-freies Salz.",
        "Polvere diretta, ogni parte secondo il proprio consumo: Part A CaCl₂·2H₂O, Part B {salt}, Part C miscela Mg MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}. Senza Part D (sale senza NaCl).",
        "Powder directly, each part by its own consumption: Part A CaCl₂·2H₂O, Part B {salt}, Part C Mg mixture MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}. Without NaCl-free salt."),
    "recipe.ballingWithoutD": (
        "Ansetzen je 1 l Lösung: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g Mg-Mischung MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}; ohne Part D.",
        "Preparazione per 1 l di soluzione: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g miscela Mg MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}; senza Part D.",
        "Preparation per 1 l of solution: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g Mg mixture MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}; without Part D."),
    "balling.presetOriginal": (
        "Original",
        "Originale",
        "Original"),
    "balling.presetMaximal": (
        "Maximal",
        "Massima",
        "Maximum"),
    "balling.presetOriginalHint": (
        "Ansatz nach H.-W. Balling: Part A bis D, mit Natron und Mg-Mischung 2 : 1.",
        "Preparazione secondo H.-W. Balling: Part A–D, con bicarbonato di sodio e miscela Mg 2 : 1.",
        "Batch after H.-W. Balling: Part A to D, with sodium bicarbonate and Mg mixture 2 : 1."),
    "balling.presetMaximalHint": (
        "Je Salz {percent} % der Löslichkeit bei 20 °C, auf ganze Gramm abgerundet; ohne Part D („Balling-Light“). In einem kühlen Raum kann es trotzdem auskristallisieren.",
        "Per ogni sale il {percent} % della solubilità a 20 °C, arrotondato per difetto al grammo; senza Part D (“Balling-Light”). In un ambiente fresco può comunque cristallizzare.",
        "Per salt {percent}% of the solubility at 20 °C, rounded down to whole grams; without Part D (“Balling-Light”). In a cool room it can still crystallise."),
    "recipe.balling": (
        "Ansetzen je 1 l Lösung: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g Mg-Mischung MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}, Part D {d} g NaCl-freies Salz.",
        "Preparazione per 1 l di soluzione: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g miscela Mg MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}, Part D {d} g sale senza NaCl.",
        "Preparation per 1 l of solution: Part A {a} g CaCl₂·2H₂O, Part B {b} g {salt}, Part C {c} g Mg mixture MgCl₂·6H₂O : MgSO₄·7H₂O = {ratio}, Part D {d} g NaCl-free salt."),
]
