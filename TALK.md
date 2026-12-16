# cppjit: Accelerating Python using C++

Python is an easy-to-use and popular programming language in the scientific community, but its performance often leaves much to be desired. As a result, most numerical and high-performance Python libraries are written in lower-level languages such as C or C++. Using these libraries from Python requires the user or the library maintainer to write additional glue code in the form of wrappers. CppJIT is a Python library that automatically generates bindings to C++ code at runtime by embedding a C++ JIT compiler. It exposes most of the C++ feature set to Python: function calls, classes and templates, exception handling across the two languages, and including C++ headers as though they were Python modules.

In this talk, we will walk through an example workflow involving simulation of a chaotic system by solving ordinary differential equations at each step of the simulation. Starting from pure Python code using SciPy and NumPy, we will gradually incorporate Boost.Odeint, a C++ library for solving ordinary differential equations, and explore how different C++ language features map to Python along the way. We will also see how CppJIT interacts with Python's Global Interpreter Lock, and how it integrates with Numba to accelerate the remaining Python code, benchmarking the speed-up at each stage.

### Outline of the talk
1. **Motivation (~3 min):** Python's performance limits, and the case for language interoperability.
2. **What is CppJIT? (~3 min):** A brief overview of CppJIT, the successor to cppyy, and how it works.
3. **The workflow (~15 min):**
    1. Introduce the problem.
    2. Implement a pure-Python simulation using SciPy and NumPy.
    3. Use Boost.Odeint through CppJIT to solve the ODEs, exploring how C++ features are used from Python.
    4. Implement multithreaded variants that release the GIL.
    5. Showcase the Numba integration.

    The simulation is visualised, and each step is benchmarked.
4. **Conclusion (~2 min):** Summary and current status of the project.
5. **Q&A (~5 min).**

The talk alternates between slides and a Jupyter notebook. A JupyterLite (Pyodide) link to the notebook will be shared with the audience (Note that multithreading and Numba are not supported in Pyodide).

### Key takeaways
- C++ libraries can be used directly from Python, with no wrapper code and no build step.
- Performance can be improved incrementally: move only the hot code into C++, measure, and repeat.

**Intended audience:** Anyone interested in performance or language interoperability.

**Prerequisites:** Familiarity with Python, NumPy and SciPy is assumed. The ability to read basic C++ helps but is not required; all C++ code is explained, or mapped to equivalent Python code, during the presentation.

I previously presented the internals of this stack to compiler developers at LLVM Social Bangalore. This talk addresses the other side: scientific Python users who want C++ performance without leaving Python.

### References
- CppJIT on GitHub: https://github.com/compiler-research/cppjit
- CppJIT on PyPI: https://pypi.org/project/cppjit/
- cppyy on GitHub: https://github.com/wlav/cppyy
- LLVM Social Bangalore talk: https://vipulcariappa.xyz/presentations/
