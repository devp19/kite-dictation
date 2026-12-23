# The film

38 seconds, made of the site's own windows and Kite's own drawing code, put together as a web page and rendered with
[HyperFrames](https://github.com/heygen-com/hyperframes). `film.js` is the whole timeline, on the beats of the music.

```sh
npx hyperframes init /tmp/film --example blank --non-interactive
python3 tools/film/build.py /tmp/film
uv run --with numpy tools/film/sound.py InventingFlight.mp3 sounds/ /tmp/film
cd /tmp/film && npx hyperframes render --quality high --output film.mp4
```

The music is "Inventing Flight" by Bryan Teoh, CC0, from [the FreePD archive](https://archive.org/details/freepd). `sounds/` needs `whoosh.mp3` and
`whoosh-short.mp3` from the HyperFrames media skill (Pixabay licence). All other sounds are made by `site/sound.js`.
