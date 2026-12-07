import mermaid from 'mermaid'

// ```mermaid → SVG in `slot`, themed from the page's tokens. Used by the markdown tab
// (preview.js) and by cards on a board (mermaid-cards.js). `dark`: the tab follows the
// system, the board follows the app. `container`: where Mermaid measures and draws it
// first; the page's body if left out. A gantt chart is as wide as it.

const cssVar = (name) => getComputedStyle(document.documentElement).getPropertyValue(name).trim()

let mermaidCount = 0

export async function mountMermaid(slot, source, dark, container) {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: 'strict',
    theme: 'base',
    fontFamily: cssVar('--font-body'),
    // SVG text labels: HTML labels would pick up the editor's paragraph styles.
    htmlLabels: false,
    flowchart: { htmlLabels: false },
    // Short dates on the axis ("26 Oct"): full ones run together on a card. A diagram's own
    // axisFormat still wins.
    gantt: { fontSize: 14, sectionFontSize: 14, barHeight: 24, axisFormat: '%-d %b' },
    themeVariables: {
      fontSize: '15px',
      todayLineColor: cssVar('--color-muted-foreground'),
      darkMode: dark,
      background: cssVar('--color-background'),
      primaryColor: cssVar('--color-card'),
      primaryTextColor: cssVar('--color-foreground'),
      primaryBorderColor: cssVar('--color-border'),
      secondaryColor: cssVar('--color-muted'),
      tertiaryColor: cssVar('--color-background'),
      lineColor: cssVar('--color-muted-foreground'),
      clusterBkg: cssVar('--color-background'),
      clusterBorder: cssVar('--color-border'),
      textColor: cssVar('--color-foreground'),
      // Accent marks the active/critical items (gantt bars, highlights).
      taskBkgColor: cssVar('--color-primary'),
      activeTaskBkgColor: cssVar('--color-primary'),
      critBkgColor: cssVar('--color-primary'),
      taskTextColor: '#ffffff',
      taskTextLightColor: '#ffffff',
      taskTextOutsideColor: cssVar('--color-foreground'),
      // Timeline/journey section colors: neutral boxes instead of derived dark grays.
      ...Object.fromEntries(Array.from({ length: 12 }, (_, i) => [
        [`cScale${i}`, cssVar('--color-border')],
        [`cScaleLabel${i}`, cssVar('--color-foreground')],
      ]).flat()),
    },
  })
  const id = `md-mermaid-${++mermaidCount}`
  try {
    const { svg } = await mermaid.render(id, source, container)
    if (slot.isConnected) slot.innerHTML = svg
  } catch (err) {
    document.getElementById(id)?.remove()
    document.getElementById(`d${id}`)?.remove()
    const error = document.createElement('pre')
    error.className = 'md-preview-error'
    error.textContent = String(err?.message || err)
    if (slot.isConnected) slot.replaceChildren(error)
  }
}
