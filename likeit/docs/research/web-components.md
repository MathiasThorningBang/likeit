# Web components i likeit-skærme?

*Dato: 2026-10-16. Grundlag: koden i* *`../Sources/likeit`* *og* *`../editor/src`, skill'en
`likeit-canvas`* *(`html-design.md`) og erfaringen med* *`screens/window/chrome.js`.*

Spørgsmålet er, om `likeit-canvas`-skill'en skal bede agenter skrive skærme med custom
elements (`<ui-header>`, `<ui-card>`) i stedet for ren HTML, så vi kan arbejde mere
komponentbaseret.

**Kort svar:** Lad være med at lave hele skill'en om. Det, der gør ren HTML hurtig i dag,
er at alt, hvad du ser, står i filen, og det er præcis det, du kan redigere i
properties-panelet. En komponent, der tegner sit indhold med JavaScript, tager det fra
dig. Men der findes en mellemvej, som løser den reelle smerte (kopieret header og footer
på seks sider), uden at panelet holder op med at virke: komponenter, der kun får delt
opførsel, mens markuppen bliver i filen. Og så JS-tegnede dele kun til chrome, som ingen
alligevel redigerer i panelet.

## Hvorfor ren HTML er hurtig i dag

Når du ændrer noget i panelet, går ændringen hele vejen tilbage til kildefilen:

```mermaid
flowchart LR
    A["Klik i frame"] --> B["closest('[data-id]')"]
    B --> C["Panelet ændrer style/tekst live"]
    C --> D["Swift: HTMLSourcePatch"]
    D --> E{"Ét åbningstag med<br/>det data-id i filen?"}
    E -- ja --> F["Skriv style/tekst ind i .html"]
    E -- nej --> G["Frame genindlæses,<br/>ændringen går tabt"]
```

Fakta fra koden:

* `HTMLSourcePatch.uniqueTag` leder i **kildeteksten** efter præcis ét åbningstag med det
  `data-id`. Ingen match eller flere match giver `nil`, og så skrives intet.

* Kun `style`-attributten og teksten i et blad-element bliver patchet. Tags inde i
  `<script>` og `<style>` springes over.

* Annotationer (`describeNote` i `Web/preview-runtime.js`) bruger klik-target,
  `closest('[data-id]')` og en selector, der går op via `parentElement`. Der er ingen
  `composedPath`.

* En frame genindlæses, når dens `.html`, `tokens.css` eller indlejrede sider ændrer sig.
  Søsterfiler som `../components/header.js` holdes **ikke** øje med.

Det er derfor, agenten og du kan skrive i den samme fil på samme tid uden at træde
hinanden over tæerne.

## Tre måder at gøre det på

| <br />                               | A. Ren HTML (i dag)    | B. "HTML web components"                        | C. Rigtige komponenter                                                        |
| ------------------------------------ | ---------------------- | ----------------------------------------------- | ----------------------------------------------------------------------------- |
| Hvad står i filen                    | Al markup              | Al markup, pakket i `<ui-header>…</ui-header>`  | Kun `<ui-header variant="dark">`                                              |
| Hvad gør JS                          | Intet                  | Tilføjer opførsel: toggle, tabs, aktiv-tilstand | Tegner indholdet (innerHTML, `<template>` eller shadow DOM)                   |
| Redigerbar i panelet                 | Alt                    | Alt                                             | Kun værtselementet. Indholdet findes ikke i filen                             |
| Annotationer                         | Præcise                | Præcise                                         | Light DOM: ok, men selector peger på genereret markup. Shadow DOM: kun værten |
| Ændring ét sted slår igennem overalt | Nej, kopier i hver fil | Nej for markup, ja for opførsel                 | Ja                                                                            |
| Hvor meget agenten skal læse         | Én fil                 | Én fil + én lille JS-fil                        | Skærmen + hver komponent den bruger                                           |
| Ligner React-handoff                 | Middel                 | Middel                                          | Mest                                                                          |

B er et etableret mønster, ikke noget, jeg finder på. Jeremy Keith og Jim Nielsen
beskrev det som "HTML web components" i 2023. Navnet er deres, og sammenligningen her er
min.

## Fordele ved komponenter (især C)

* **Én ændring, alle sider.** Websitets `AGENTS.md` siger i dag, at header og footer er
  kopieret ind i alle seks sider i `screens/pages/` og skal ændres i hver. Det er
  præcis den slags, komponenter fjerner.

* **Færre tokens per ændring for agenten.** En ny nav-knap er én diff, ikke seks. Det
  betyder mere, jo flere sider et projekt får.

* **Varianter som attributter.** `<ui-card state="hover">` er hurtigere at sætte op i
  et board end at kopiere en hel skærm for at vise én tilstand.

* **Konsistens.** Når en komponent kun findes ét sted, kan den ikke glide fra hinanden
  mellem sider.

* **Tættere på koden, der bygges.** Både websitet (Next.js) og appens web-dele er
  komponentbaserede. Overdragelse bliver mere én-til-én.

* **Vi gør det allerede og det virker.** `screens/window/chrome.js` tegner sidebar og
  toolbar til alle skærme i dette board ud fra attributter på `<body>`. Det har holdt
  chrome'en i takt med appen i mange iterationer.

## Ulemper (og hvor de rammer likeit)

* **Panelet holder op med at virke på indholdet.** Det er den store. Det, en komponent
  tegner, findes ikke i kildeteksten, så `HTMLSourcePatch` har intet at patche. Det ser
  vi allerede med chrome'en: `DESIGN.md` i denne mappe må skrive, at chrome kun kan
  ændres i `chrome.js`. For de dele er likeit så bare en browser.

* **Shadow DOM skjuler elementer for appen.** Klik inde i en shadow root retargetes til
  værten, og `document.querySelector` kan ikke nå ind. Annotationer og valg rammer
  derfor hele komponenten, ikke knappen i den. Tokens virker dog stadig, for CSS custom
  properties arves ind gennem shadow-grænsen, men sidens `<style>`-blok gør ikke.

* **Ingen live reload, når komponenten ændres.** Frames genindlæses ikke, når en delt
  `.js`-fil ændres. Du ser først ændringen, når skærmens egen fil ændres. Det kan rettes
  i `CanvasController.reloadChangedFiles`, men det er en ændring i appen.

* **ES-moduler virker sandsynligvis ikke.** Frames er sandboxet uden
  `allow-same-origin` (opaque origin), og `mdfile://`-handleren sender ingen
  CORS-headers. `<script type="module">` og `import` fejler derfor formentlig. **Ikke
  testet.** Klassiske `<script src>` med `customElements.define` virker, som `chrome.js`
  viser.

* **Snapshots.** `FrameSnapshotter` venter på billeder i dokumentet, men går ikke ind i
  shadow roots. Billeder inde i en komponent kan mangle på zoomet-ud-billedet.

* **Agenten skal holde flere filer i hovedet.** I dag kan en agent læse én fil og vide
  alt. Med komponenter skal den også læse hver komponent for at forstå, hvad der vises,
  og den kan komme til at ændre komponenten, når du kun ville ændre én side.

* **Skill'en bliver længere.** Regler for hvornår noget bliver en komponent, hvor de
  ligger, navngivning og attributter. Hver regel er noget, agenter kan misforstå.

## Anbefaling

1. **Behold A som standard i** **`likeit-canvas`.** Skærmindhold er ren HTML med `data-id`.
   Det er det, der gør likeit til et designværktøj og ikke bare en preview.
2. **Tillad C kun for chrome:** gentagne rammer, som ingen designer i panelet
   (vindues-chrome, site-header og -footer). Én klassisk JS-fil per projekt, f.eks.
   `screens/shared/chrome.js`, light DOM, ingen shadow DOM. Det er det, vi allerede gør
   i appens board, bare skrevet ned som regel.
3. **Brug B til opførsel**, når en skærm skal kunne klikkes (tabs, menuer, toggles), så
   markuppen bliver i filen og forbliver redigerbar.
4. **Hvis vi vil længere**, er der tre ændringer i appen, der skal til først:
   genindlæs frames når en `.js`, de loader, ændres; brug `composedPath()` i
   `describeNote` og ved valg; og CORS-headers i `mdfile://`, hvis moduler skal virke.

Et godt første forsøg: lav websitets header og footer om til én `chrome.js` som i
punkt 2, og se om det føles hurtigere eller langsommere at arbejde med i en uge.

## Anbefalingerne forklaret

**1. Behold A som standard.** Skærmindhold forbliver ren HTML med `data-id`. Properties-panelet skriver ændringer tilbage i kildefilen via `HTMLSourcePatch`. Det virker kun, når markuppen står i filen. Derfor er likeit et designværktøj og ikke kun en preview.

**2. Tillad C kun til chrome.** Chrome er de gentagne rammer, som ingen designer i panelet. Eksemplerne er vindues-chrome og site-header og -footer. Brug én klassisk JS-fil per projekt, light DOM og ingen shadow DOM. Det gør `screens/window/chrome.js` allerede. Reglen skriver det kun ned.

**3. Brug B til opførsel.** I B bliver al markup i `.html`-filen. Custom elementet pakker den ind og tilføjer kun opførsel i `connectedCallback`. Det kan være tabs, menuer eller toggles. `HTMLSourcePatch` finder stadig ét åbningstag med det `data-id` i kildeteksten. Annotationer bruger stadig `closest('[data-id]')` og rammer det rigtige element. Du får altså en klikbar skærm uden at miste panelet.

I skærmens `.html`:

```html
<ui-tabs>
  <button data-id="tab-a" aria-selected="true">Overblik</button>
  <button data-id="tab-b" aria-selected="false">Detaljer</button>
  <div data-id="panel-a">Første panel</div>
  <div data-id="panel-b" hidden>Andet panel</div>
</ui-tabs>
<script src="../shared/tabs.js"></script>
```

I `screens/shared/tabs.js`:

```js
customElements.define('ui-tabs', class extends HTMLElement {
  connectedCallback() {
    const tabs = [...this.querySelectorAll('button')]
    const panels = [...this.querySelectorAll('[data-id^="panel"]')]
    tabs.forEach((tab, i) => tab.onclick = () => {
      tabs.forEach((t, j) => t.setAttribute('aria-selected', j === i))
      panels.forEach((p, j) => p.hidden = j !== i)
    })
  }
})
```

Scriptet er klassisk, ikke `type="module"`. Dokumentet formoder, at moduler fejler i frames, men det er ikke testet. Klassiske scripts virker, som `chrome.js` viser.

Med C ville `<ui-tabs>` selv skrive knapperne og panelerne med `innerHTML`. Filen ville kun indeholde `<ui-tabs></ui-tabs>`. Panelet ville ikke finde et `data-id` i kildeteksten, og patchen ville ikke skrive noget. Annotationer ville pege på genereret markup.

**4. Hvis vi vil længere.** Appen skal først ændres på tre punkter. Frames skal genindlæses, når en `.js`-fil, de loader, ændrer sig. `describeNote` og valg skal bruge `composedPath()`. `mdfile://` skal sende CORS-headers, hvis moduler skal virke. Det behøver vi kun, hvis vi vil have flere komponenter end chrome.

**Første forsøg.** Saml websitets header og footer i én `chrome.js` efter punkt 2. Arbejd sådan i en uge. Vurder derefter, om det føles hurtigere eller langsommere.

##
