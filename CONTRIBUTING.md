# Build likeit yourself

Most people should just [download the app](https://github.com/MathiasThorningBang/likeit/releases/latest). This is for
trying a change or reading along in the code.

You need Swift 6 (the Xcode Command Line Tools:
`xcode-select --install`).

```sh
git clone https://github.com/MathiasThorningBang/likeit ~/Developer/likeit
cd ~/Developer/likeit
./build.sh   # builds and installs /Applications/likeit.app
open -a likeit
```

## Working on it

Changes in `editor/src/` need a bundle rebuild before `./build.sh`:
`cd editor && node build.mjs` (install its dependencies once with `pnpm dlx npm@10 ci`).
The built bundles, `Sources/likeit/Web/*.bundle.js`, are in the repo because `build.sh`
doesn't run the JS build, so building the app needs only the Xcode tools. On a fresh
clone, run `swift build` once before `node build.mjs`: the script copies Sparkle's
license from its checkout into `THIRD_PARTY_NOTICES.md`.

`./build.sh --dev` is for trying a change: a debug build, which compiles three to five times faster,
then it quits likeit, installs the new build and opens it. Judge a board's speed on a build
without it.

likeit is early. The app started as a fork of
[markdown-editor](https://github.com/MathiasThorningBang/markdown-editor) and had the working
name LocalCanvas.
