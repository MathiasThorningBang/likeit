# Fanegrupper efter projekt (#16)

Design til [#16](https://github.com/MathiasThorningBang/likeit/issues/16), bygget i appen. Skærmene ligger til højre for dette dokument på boardet.

Når man har filer fra flere projekter åbne, bliver topbaren en lang række faner uden orden. Forslaget samler fanerne i én gruppe pr. projektmappe, lader gruppen bære farven og giver venstre kolonne to niveauer: alle projekter, eller ét projekts mappe.

## Flowet

```mermaid
flowchart LR
    P["Projects<br/>alle projekter med åbne faner"] -->|Klik på et projekt| F["Mappen<br/>projektets filer"]
    F -->|Pil tilbage| P
    F -->|Højreklik på gruppenavn| M["Gruppemenu<br/>navn, farve, skjul, luk"]
    F -->|Hover på foldet gruppe| H["Skjulte faner<br/>klik åbner en"]
    F -->|Klik på gruppenavn| F
```

## Topbaren

**Grupper laver sig selv.** En fane hører til sit projekt: den nærmeste mappe op til fire niveauer over filen med et board, `AGENTS.md`, `CLAUDE.md`, `.git` eller `package.json`, ellers filens egen mappe. Ingen skal oprette eller vedligeholde grupper. En gruppe står, hvor dens første fane blev åbnet, og nye faner fra samme projekt lægger sig sidst i gruppen.

**Gruppen ejer farven.** Det er den eneste farve i topbaren. Gruppen ligger på en svag tone af sin farve, og fanerne har en lidt mørkere tone af samme farve. Filtypen vises med et lille ikon i én farve: dokument for md, `</>` for html, to forbundne rammer for canvas og `{}` for kode. Typefarverne (CANVAS, HTML, MD) bliver i sidebaren, hvor de hjælper, når man scanner en liste, og ikke konkurrerer med gruppefarverne.

**Den aktive fane** er hvid med blåt typeikon og et luk-kryds. Blå er accenten, så det er den samme markering som andre steder i appen.

**Navne** skrives som filnavnene i sidebaren: bindestreg bliver mellemrum, og første bogstav bliver stort. Mappen `design-test` hedder "Design test" i topbaren.

## Foldning

Et klik på gruppens navn folder den sammen, og et klik mere folder den ud. Det er det samme som i Chrome og Figma. En foldet gruppe viser navnet og antallet af skjulte faner i gruppens farve.

Når man holder musen over en foldet gruppe, bliver navnet lidt mørkere, og en liste viser de skjulte faner. Et klik på en af dem åbner fanen og folder gruppen ud.

## Gruppemenuen

Højreklik på et gruppenavn åbner en popover under navnet med:

- navnet, som kan rettes. Det starter med mappens navn, og en lille tekst siger "Named after its folder".
- fire farver: teal, rose, amber og slate. Den valgte har en ring.
- "Group with parent folder", der samler gruppen med overmappen (fx md-projekter under én fælles mappe), og "Split into subfolders", der fortryder det.
- "Hide tabs" eller "Show tabs", og "Close N tabs".

Mens menuen er åben, har gruppenavnet en ramme i gruppens farve, så man kan se, hvilken gruppe den hører til.

## Venstre kolonne

Kolonnen viser altid ét niveau, aldrig begge på én gang.

- **Projects:** én række pr. projekt med åbne faner. Hver række har et mappeikon i gruppens farve, stien og antallet af åbne faner. Et klik går ind i mappen.
- **Mappen:** projektets filer som i dag, sorteret efter type, med en pil foran navnet, der går tilbage. Filer, der er åbne i en anden fane, har en grå prik.

Den aktive fane bestemmer, hvilket projekts mappe der vises. Højreklik på et projekt giver Show in Finder og Copy Path. Højreklik på en mappe i projektet giver også "New Group from Folder": mappens faner får deres egen gruppe, og "Group with parent folder" lægger dem tilbage ([#42](https://github.com/MathiasThorningBang/likeit/issues/42)). Kolonnen kan gøres 200–400 pt bred ved at trække i kanten, og et dobbeltklik på kanten nulstiller den til 240.

## Skærmene på boardet

| Ramme | Fil | Viser |
|---|---|---|
| Projects | `screens/window/tabs-nav-projects-tint.html` | Venstre kolonne på øverste niveau |
| Mappen | `screens/window/tabs-nav-projects-folder-tint.html` | Udgangspunktet: tre grupper, Mcp server foldet |
| Gruppemenu | `screens/window/tabs-nav-group-menu.html` | Højreklik på "Design test" |
| Foldet, hover | `screens/window/tabs-nav-group-hover.html` | Hover på "Mcp server" |

Skærmene sættes op med attributter på `<body>`, og selve vinduet tegnes i `screens/window/chrome.js` og `app.css`:

- `data-tabgroups="tint"`
- `data-level`
- `data-collapsed`
- `data-groupmenu` og `data-grouphover`

## Fravalgt

Rammerne står i rækken "Tidligere varianter" under flowet.

- **Farvede chips** (`data-tabgroups="chip"`): gruppenavnet i en mættet chip og fanerne med typefarver. Det gav for mange farver i topbaren.
- **Filnavn i typens label** (B, `data-names="label"`): fanerne blev endnu mere farvede, og typen kunne kun aflæses på farven. Det blev heller ikke en indstilling, fordi likeit holder sig til "brand, not settings".
- Stripe, prefix, chrome, vertical, drill og crumb fra de første runder ligger i `screens/archive/`.

## Åbne spørgsmål

- **Farver:** Er fire farver nok? Ved mere end fire åbne projekter går farverne igen.
- **Højreklik:** Er højreklik til gruppemenuen let nok at finde? Menuen kan også åbnes med "Edit Group…" på en fane.
- **Mørkt tema:** Det er ikke tjekket på skærmene endnu.
