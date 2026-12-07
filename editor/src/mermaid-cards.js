// Mermaid for cards on a board, in its own file (canvas-mermaid.js): canvas.js adds it the
// first time a card has a diagram, so boards without one don't load it.
import { mountMermaid } from './mermaid.js'

window.mountMermaid = mountMermaid
