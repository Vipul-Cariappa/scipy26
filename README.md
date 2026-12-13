# SciPy Presentation Slides

`src/lorenz-odeint-demo.ipynb` — accelerating a Python tool with C++. It takes a
Lyapunov-exponent sweep of the Lorenz system from SciPy to
[Boost.Odeint](https://www.boost.org/doc/libs/release/libs/numeric/odeint/) one
piece at a time through [cppjit](https://github.com/compiler-research/cppjit),
with no bindings written and nothing compiled ahead of time.

## Requirements

- [micromamba](https://mamba.readthedocs.io/en/latest/user_guide/micromamba.html)
- Boost headers on the system include path (`/usr/include/boost`). They are not
  in `environment.yml`; on Debian/Ubuntu `apt install libboost-dev`, on Arch
  `pacman -S boost`.

## Running the notebook locally

```bash
git clone --recurse-submodules git@github.com:<you>/scipy26.git
cd scipy26
micromamba env create -f environment.yml      # creates the `scipy26` env
micromamba run -n scipy26 jupyter lab src/lorenz-odeint-demo.ipynb
```

`environment.yml` installs cppjit from the
[`dev/scipy26`](https://github.com/Vipul-Cariappa/cppjit/tree/dev/scipy26)
branch, which carries fixes the talk depends on and which are in no release.
Building it needs the clang/LLVM 23 packages the environment pins, so the first
create takes a while.

To run the whole thing non-interactively:

```bash
micromamba run -n scipy26 jupyter nbconvert --to notebook --execute \
    --output-dir /tmp --output out.ipynb src/lorenz-odeint-demo.ipynb
```

Expect a few minutes: the sweep is 800 values of rho and the chaos map is 14 400
cells.

### Working on cppjit itself

The `cppjit/` submodule is installed **editable**, so changes under
`cppjit/python/` take effect immediately. After any change under `cppjit/src/`:

```bash
cd cppjit
micromamba run -n scipy26 pip install --no-build-isolation -ve . \
    --config-settings=build-dir=build --config-settings=cmake.build-type=Release
cd test && micromamba run -n scipy26 python -m pytest -ra --tb=short
```

## Building the JupyterLite site

The talk is also published as a [JupyterLite](https://jupyterlite.readthedocs.io/)
site that runs in the browser with no server, using the **xeus-python** kernel
from [emscripten-forge](https://emscripten-forge.org/). Everything that
configures it is in `jupyterlite/`.

```bash
micromamba env create -f jupyterlite/build-environment.yml   # the `scipy26-wasm` env
cd jupyterlite
micromamba run -n scipy26-wasm jupyter lite build --contents ../src --output-dir ../dist
```

Build from inside `jupyterlite/`: it is the JupyterLite *lite dir*, so the
config files there are picked up automatically, and `empack_config` is resolved
relative to the working directory. The build creates the WebAssembly
environment itself from `jupyterlite/environment.yml` — no emsdk and no source
builds are needed.

Then build the reveal.js deck into the same output directory:

```bash
micromamba run -n scipy26-wasm ./jupyterlite/build-slides.sh dist
```

Serve it:

```bash
micromamba run -n scipy26-wasm python -m http.server -d dist 8000
```

- <http://localhost:8000/slides.html> — the talk, as reveal.js
- <http://localhost:8000/lab/> — the live JupyterLite site beside it

`dist/` is about 160 MB, most of it the wasm CPython and the packed conda
environment. CI publishes it to GitHub Pages on every push to `main`
(`.github/workflows/deploy.yml`); set the repository's Pages source to
"GitHub Actions".

### Known limits of the browser build

- **cppjit does not run in the browser.** It is not on emscripten-forge and
  would have to be cross-compiled; see the note at the top of
  `jupyterlite/environment.yml`. The cppjit cells therefore fail there, so the
  notebook must be published with its outputs saved for the results to be
  visible at all. Re-execute it and commit the result before publishing --
  the outputs currently stored in the notebook are from a partial run.
- **`jupyterlab-rise` does not work under JupyterLite.** Its presentation mode
  is served by a Jupyter *Server* extension (`extension_url = "/rise"`), and
  JupyterLite has no server, so the toolbar button opens a 404. That is why the
  deck is built statically with nbconvert instead. The extension is still
  installed for presenting from a real Jupyter server locally.
- **No threads.** The wasm CPython is single-threaded, so the
  `ThreadPoolExecutor` and `numba.prange` steps show no speed-up in the browser.

## Presenting

The deck is `dist/slides.html`: reveal.js, with the notebook's saved outputs and
no live kernel. `jupyterlite/build-slides.sh` vendors reveal.js into the site
rather than loading it from a CDN, so presenting does not depend on the network.

Structure: each `## Step N` header is a horizontal slide (right arrow moves
between steps), and its code, output and follow-up prose are vertical subslides
beneath it (down arrow). 13 slides, 27 subslides.

Sizing lives in `jupyterlite/slides.css` -- nbconvert's defaults put code at
19px against 40px prose, which is unreadable from the back of a room.
`jupyterlite/slides-fit.js` scales down the handful of slides whose code cells
are too long to fit at that size; both are inlined into the deck, so
`slides.html` is a single self-contained file you can open from a USB stick.

To present with a live kernel instead -- where the cppjit cells really run --
use a local Jupyter server, where RISE works:

```bash
micromamba run -n scipy26 jupyter lab src/lorenz-odeint-demo.ipynb
```

and use the RISE button in the toolbar.
