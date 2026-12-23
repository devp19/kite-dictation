# The film

47 seconds. You poke Kite on the home page, she comes after your pointer, bursts out of the browser, does an evening's work on
your Mac and dives back into the page. It is the real page, the site's own windows and Kite's own drawing code, put together as
a web page and rendered with [HyperFrames](https://github.com/heygen-com/hyperframes). `film.js` is the whole timeline, on the
beats of the music. The list in it is what Kite types for the sentence that is said.

```sh
npx hyperframes init /tmp/film --example blank --non-interactive
CHROME=<a Chromium> node tools/film/page.mjs /tmp/film <folder with playwright-core>    # photographs the home page
python3 tools/film/build.py /tmp/film
uv run --with numpy tools/film/sound.py InventingFlight.mp3 sounds/ /tmp/film
cd /tmp/film && npx hyperframes render --fps 60 --quality high --output film.mp4
```

The music is "Inventing Flight" by Bryan Teoh, CC0, from [the FreePD archive](https://archive.org/details/freepd). `sounds/` is
the `sfx` folder of the HyperFrames media skill (Pixabay licence). All other sounds are made by `site/sound.js`.
