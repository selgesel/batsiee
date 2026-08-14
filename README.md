# batsiee
Flappy bird clone

## Development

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
