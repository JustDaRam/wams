# Wams

A Mac app that puts a soft, moving light around the edges of your screen.
The light glows with the song's beat and turns one step for every word sung, or every
syllable when a song's word times aren't known.
When nobody is singing it turns with the beat instead.

## Installing

1. **[Download Wams](https://github.com/JustDaRam/wams/releases/latest/download/Wams.dmg)**, open it and drag Wams onto Applications.
2. Open Wams from Applications. macOS will say it can't check who made it, because the app isn't registered with Apple. Click Done.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway** next to Wams.
4. When asked, allow system audio, so the light can follow your music, and Spotify or Music, for the song, its cover and lyrics.

You only do this once: Wams keeps itself up to date. Songs, covers and lyrics need the Spotify or Music app on your Mac, not a browser.

## Using it

- Open `Wams.app`, then click its icon in the Dock or the W in the menu bar.
- Choose Dance and allow system audio when macOS asks.
- Open the app again, or choose Open Wams, for all the settings, the color wheel and the player.
- Pick Automatic, the first color swatch, and the light takes its colors from the playing song's album cover and
  changes with each song. It needs Spotify or Music linked. While a full-screen scene such as Blueprint fills the lock
  screen or the lyrics window, the light takes that scene's colors instead.
- Pick RGB, the last color swatch, for a full rainbow that turns with the music.
- The panel has three tabs, each with its own on/off switch: **Light**, **Lyrics** and **Lock Screen**.
- **Lyrics** sets where the words go (a window, the desktop where they never catch clicks, or both) and how the
  **Text** looks: 35 styles, font, size and color. Timing and other fine tuning are under **More**. **Lyrics in**, also there, picks the language for songs that come in several, such as Hindi, Tamil and Telugu. If a song has
  only line times, its words are spaced out within each line.
- The lyrics window comes up by itself when Wams opens. To have the words on the desktop instead, choose Desktop under **Where**.
- The lyrics window has three views, named at its top right: **Full cover**, **Side by side** and **Lock screen**.
  **Style** shows all 35 styles moving at once, **Text** sets the font, size and color with a live preview, and in the Lock screen view
  **Background** picks what is behind the words. ← and → step through styles, or backgrounds in the Lock screen view.
- If the song is playing on another device, such as your phone, the light turns with its words instead of its beat.
- In Full cover and Side by side, click a line to jump to it. Space plays and pauses, ⌘← and ⌘→ change songs, ⌃⌘F goes full screen.
- **Lock Screen** shows the light and lyrics while the Mac is locked. macOS has no official way to do this, so a
  macOS update could stop it working. Its background is the album cover, your own wallpaper, or a moving scene that
  writes the lyrics as they are sung: Code, with a whole program around them, Departures, Blueprint, Studio, Neon, Showreel, a fast edit with another view for every line, or a place to look at: Skyline or Space. It appears on every display when
  the Mac locks, clears when you click or press a key to sign in, and returns eight seconds after the last one.
  Moving the mouse leaves it up. The lock screen has its own lyric style; font, size and color are shared.
- Spotify covers are fetched from Spotify's own picture servers and kept in memory only.
- Lyrics and word times come from LRCLIB, a free lyrics service, for songs in Spotify or Music. Wams
  sends it the song's title, artist and length. To send
  nothing, turn off both Lyrics and "Turn with each word".
  LRCLIB doesn't say its lyrics are licensed, so use a licensed service before sharing the app.
- To control songs, click Link Spotify or Music and allow it when macOS asks.
- The voice is picked out on your Mac with the voice isolation built into macOS.
- It listens only to the Spotify and Music apps, so videos, calls and games never set the light off. It never uses the microphone and saves no sound.
- On Macs with a camera notch the light curves around it. To see that on any Mac, quit Wams and run
  `open Wams.app --args -tryNotch YES`.
- Needs macOS 14.4 or later.

## Updates

Wams looks at this repo's newest release shortly after it opens and twice a day. It downloads a new version by itself and puts it in
place when you click **Restart to update** or quit. **Keep Wams up to date**, at the bottom of the panel, turns that off. Checking
sends GitHub nothing about you or your music. An update is only installed if it carries the same signature as the copy you have.

## Building

`./build.sh` (needs Xcode) runs the checks and makes `Wams.app` for this Mac, `Wams.dmg` for people who are new to Wams, and `Wams.zip`
for copies that update themselves, for Apple and Intel Macs. The shared copies are signed with a key called "Wams Updates", kept in
the maker's keychain. Without that key they are unsigned and can't update themselves. Wams isn't notarized by Apple, so people have
to click Open Anyway in System Settings > Privacy & Security the first time; the DMG window says so.

`./release.sh 0.3 "What is new"` builds that version and publishes it, and every copy of Wams picks it up.
