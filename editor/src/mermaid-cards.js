// Mermaid in its own file (canvas-mermaid.js), shared by the board and the markdown tab:
// canvas.js and preview.js add it the first time there's a diagram, so boards and documents
// without one don't load it.
import { mountMermaid } from './mermaid.js'

window.mountMermaid = mountMermaid
