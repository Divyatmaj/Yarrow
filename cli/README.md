# yarrow for the terminal

A small command that does two of the app's jobs without opening the app. It only reads files. It can't delete anything.

```sh
yarrow big                      # the 20 biggest files in your home folder
yarrow big --min-mb 500 ~/Movies
yarrow dupes ~/Documents        # identical files, and which copy to keep
```

It's written in [Blood](https://github.com/anomalyco/blood), a new language I wanted to try. Blood is pre-alpha, so an update may break this. The Mac app doesn't use this folder and doesn't need Blood.

## Build

You need Blood 0.0.28 and the Xcode Command Line Tools.

```sh
cd cli
blood test
blood build -o yarrow
```

## How it differs from the app

- It skips the same folders as the app: `Library`, hidden folders, `node_modules`, app bundles and so on.
- A file that can't be read to the end is left out and counted, never guessed at.
- `big` shows a file's full length. The app shows the space it takes on disk, which can be smaller.
- `dupes` has to read files to compare them. If iCloud has moved some out of your Mac, macOS downloads them again, so pick a folder if you're on mobile data.
