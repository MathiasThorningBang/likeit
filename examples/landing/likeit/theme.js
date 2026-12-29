// The toggle sets data-theme on <html>, which tokens.css prefers over the system's choice.
// Until it is used, the page keeps following the system.
const root = document.documentElement
const system = matchMedia('(prefers-color-scheme: dark)')
let chosen
try { chosen = localStorage.theme } catch {}
const sync = () => {
  root.dataset.theme = chosen || (system.matches ? 'dark' : 'light')
  document.querySelector('[data-id="nav-theme"]').setAttribute('aria-pressed', String(root.dataset.theme === 'dark'))
}
sync()
system.addEventListener('change', sync)
document.querySelector('[data-id="nav-theme"]').addEventListener('click', () => {
  const swap = () => {
    chosen = root.dataset.theme === 'dark' ? 'light' : 'dark'
    try { localStorage.theme = chosen } catch {}
    sync()
  }
  document.startViewTransition ? document.startViewTransition(swap) : swap()
})
