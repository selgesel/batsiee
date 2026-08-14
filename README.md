# batsiee
Flappy bird clone

## Development
The game is written in Odin, and the build script is written in Python.

The build script allows for two modes: debug and release, and when using the debug mode it's possible to enable hot-reloading of the game's DLL to speed up development.

When in release mode, the game is statically built, producing a completely portable executable (save for OS and C standard libraries).

### Release Builds
To bundle the game so they can be run on target platforms use the following command:

```sh
$ python3 build.py release -t <windows|linux|macos|web>"
```

#### Building for the Web
To build the release version of the game for the `web` you will need to install [Emscripten](https://emscripten.org/) and make sure that emsdk is loaded to your environment

e.g.
```batch
D:\path\to\game> D:\path\to\emscripten\emsdk\emsdk_env.bat
D:\path\to\game> python3 build.py release -t web
```

## License
MIT
