# Viewer DUO for Android

The Android version of Viewer DUO. It turns pages exactly as the iPhone app does: the mechanics of the paper, the
hand that turns it and the typesetting of texts are the same code, carried over line for line and held to records
made by the iPhone app's own code.

iPhone 版と同じ紙めくり・同じ組版で動く Android 版です。

## What is in it / できること

- 本棚（布装の表紙、続きから読む、ファイルの追加：TXT・PDF・画像の ZIP/CBZ）
- 紙めくり（ドラッグ・はじく・端をタップ）。端をタップすると手があらわれてめくる
- 拡大：二本の指で広げると本そのものが大きくなり（5 倍まで）、指一本で動かせる。PDF・漫画はダブルタップでも。拡大中の
  ページは細かく刷り直すので文字がくっきりする
- キーボード（矢印・Page Up/Down・スペース、Ctrl と＋－０で拡大）、マウスのホイール、設定でオンにすれば音量ボタンでもめくれる
- 自動めくり：1ページにかける時間を 2 秒〜10 分で自由に。手つき／手だけ消す、を同じパネルで選べる
- 縦書き・ふりがな・傍点・縦中横、紙の色、文字の大きさ、行間、余白、机
- 設定は本棚の歯車からも、本を開いて「あ」からも選べる。本棚ではページが見えないので、選んだ紙と文字で刷った見本を
  いちばん上に置く（本と同じ組版・同じ描画で刷る）
- 横長の画面・折りたたみ端末では見開き（折り目が本の背になる）
- 文言はすべて日本語と英語

まだ無いもの（iPhone 版にはある）：EPUB、名作文庫、検索、しおり・マーカー・メモ、読書日誌、朗読、2 冊を並べる比較。

## Where things are / 構成

| Folder | What |
|---|---|
| `core/` | Pure Kotlin, nothing of Android: the paper (`CurlEngine`), the hand (`TurningHand`), the sheets to draw (`Scene`), a closer look (`CloseUp`), reading texts (`TextMarkup`, `BookText`), the typesetter (`Typesetter`), the list of books (`Shelf`), words in two languages (`L10n`). Tested on any machine. |
| `app/` | The app: OpenGL ES 3 drawing (`gl/`), printing pages and reading files (`book/`), what is kept (`data/`), the screens in Compose (`ui/`). |
| `scripts/` | What CI runs in the emulator: pictures of every screen and a walk through the app. And `signer.py`, which says with which key an APK is signed. |

Every word shown on the screen is written as `L10n.t("日本語", "English")`, so the two languages cannot drift apart.

The sample books and the pictures of the hand are the iPhone app's own files (`../ViewerDUO/Resources`); the build copies
them in.

## Building / ビルド

```bash
cd android
./gradlew :core:test          # the shared code against the iPhone app's records (needs no Android SDK)
./gradlew :app:assembleDebug  # app/build/outputs/apk/debug/app-debug.apk
```

`core` can also be tested by itself on a machine without the Android SDK:

```bash
cd android/core && ../gradlew test
```

After the iPhone app's page turning or reading of texts was changed on purpose, write the records down anew with
`scripts/golden.sh` (in the repository's root; needs a Swift compiler), so that both apps stay alike.

## CI

`.github/workflows/android.yml` runs for `dev/**` branches when something under `android/` changes. It tests `core`,
builds the app, keeps the APK as the artifact **ViewerDUO-android-debug**, takes pictures in an emulator and walks
through the app as a reader would (`scripts/walk.py`). The walk has four parts:

- `start`: the app from cold, twelve times, three of them on a new reader's telephone;
- `reading`: the settings at the shelf with no book open (the sample of a page printed on the paper chosen, a choice
  made there kept inside the book and one made in the book shown there), the build named in the word about the app,
  pages turned by a tap and by a finger drawn
  across them (from either half of the page), a closer look at
  the page and back, a keyboard's keys, the buttons for the volume, the time a page stays, pages that turn themselves
  with and without the hand, place and choices kept after the app was closed, and the book still open after the
  system has put the app away;
- `files`: books handed over by another app (a text in Shift_JIS, a PDF, the same PDF a second time, pictures in a
  CBZ, pictures in a ZIP whose names are in Shift_JIS, photographs that a camera stored lying on their side or upside
  down), one of them taken down from the shelf again, and a file that is no book;
- `update`: the build just made is put on over the app under the public link, as a reader does who fetches a newer
  build. The shelf with a book of the reader's own, the place in a book and the letters chosen must still be there,
  and the word about the app must name the new build. A build that cannot read what the one before it wrote down
  fails here, before it reaches anybody's telephone. The part is left out while the link is closed, and while the app
  under it is signed with another key.

`scripts/ci_emulator.sh` runs all of it. No emulator is used for long: every part begins in a newly started emulator
(the same telephone, the app still on it), and a part during which the emulator stops answering is walked once more:
that says nothing about the app. After two that fell over the part is walked in an emulator that draws another way
(`-gpu swangle_indirect`). What the emulator, the telephone and the machine last said is printed each time, with what
the machine kept of the emulator: where it stood, the numbers it was drawing with, and the shaders in its memory that
take entries of lists by numbers they work out.

That is how the reason was found for which emulators fell over in walk after walk. The emulator's own program for
drawing without a graphics chip (SwiftShader, the older one that speaks OpenGL) went astray in a picture of this
app's shelf: the cloth of a cover was painted as one gradient of four colours. For more than two steps the system's
drawing library takes the colours out of lists, by a number it works out for every dot, and that program read the
lists at a number nobody had set. The mistake is the emulator's (one that draws with ANGLE lived through every walk),
but the cover is painted in two layers of one step each now, which looks the same and is drawn without lists. A
gradient of more than two steps (four colours, say) on a screen of this app would bring the trouble back; in a
picture drawn into a bitmap (the desk, the pages) it does no harm.

The telephone's own home screen stops answering in about one emulator in five, and the system's notice of that would
lie over the app and take the touches meant for it. The script asks the system not to show such notices; whether the
app itself stopped answering or fell over is read in the telephone's log instead. Should a notice lie over the app
all the same when something is tried and does not work, the walk ends there (`walk.py` ends with 4) and the part is
walked again in a new emulator.

The APK is signed with a key for trying out, `preview.keystore`, which lies in this repository with its password
(`app/build.gradle.kts`) and is the same for every build: a newer build installs over the one before it, and the shelf
stays. Which build is on a telephone is said under "About this app" at the shelf (`0.1` and the commit CI built). The
builds that show no version there were signed with keys that each CI run made for itself; such a build has to be
uninstalled once. After every build CI asks the app whether it is signed with this key (`scripts/signer.py`; the
SHA-256 of the key's certificate is in the workflow). The key is no secret, so anybody can sign an app with it: it
says nothing about where an APK comes from, and only the APK under this repository's own link should be installed.
Nothing is signed for release and nothing is sent to a store. A key for a store must never be put into the repository.

CI の APK は試作版専用の鍵 `preview.keystore` で署名されています。鍵はパスワード（`app/build.gradle.kts`）と一緒にこの
リポジトリに置いてあり、どのビルドも同じ鍵なので、新しい版は前の版の上にそのまま入り、本棚も残ります。入っている版は
本棚の「このアプリについて」で分かります（`0.1` と、CI がビルドしたコミット）。そこにバージョンが出ない版は、CI が
実行のたびに作っていた別々の鍵で署名されているので、一度だけアンインストールが必要です。CI はビルドのたびに、APK が
この鍵で署名されているかを確かめます（`scripts/signer.py`。鍵の証明書の SHA-256 はワークフローにあります）。さらに、
公開リンクにある版の上に新しいビルドを入れて、本棚・読みかけの位置・設定が残ることも毎回確かめます（walk の `update`）。この鍵は
公開されていて誰でも署名に使えるので、APK の出どころを保証するものではありません。APK はこのリポジトリの公開リンクから
だけ入れてください。Play ストア用の署名や提出は何も行いません。ストア用の鍵は決してリポジトリに置かないでください。

### The public link / 公開リンク

A build that came through the whole run is also put under the prerelease **android-preview**, if there is one, where
anyone can fetch it without an account:
`https://github.com/snarfnet/ViewerDUO/releases/download/android-preview/ViewerDUO-android.apk`.
The words on that page are `android/preview.md`.

- **To open the link**, a person makes the prerelease: open
  `https://github.com/snarfnet/ViewerDUO/releases/new?tag=android-preview&target=dev/review-2026-11-04&prerelease=1&title=Viewer+DUO+for+Android+preview`
  and press "Publish release". CI (the job `link`) only fills a release that is there and never makes one.
- **To close it**, delete the release and its tag. It stays closed until somebody makes the prerelease again.

CI を最後まで通ったビルドは、プレリリース **android-preview** があればそこにも置かれ、アカウントなしで誰でも落とせます。
ページの文面は `android/preview.md` です。

- **開く**：上の `releases/new?...` のリンクを開いて「Publish release」を押す。CI はすでにあるリリースに APK を入れるだけで、
  自分ではリリースを作りません。
- **閉じる**：リリースとそのタグを削除する。プレリリースを作り直すまで閉じたままです。

## Pictures by hand / スクショ用の起動

```bash
adb shell am start -n com.tokyonasu.viewerduo/.MainActivity --es lang ja --es shot hand --es book story --ei page 3
```

`shot`: `shelf`, `settings` (the settings at the shelf), `reader`, `controls`, `curl` (a page held half turned), `hand` (the hand a moment into a turn),
`auto` (the panel for pages that turn themselves), `look`, `running`, `zoom` (a closer look at the page). `book`:
`story` or `guide`. `lang`: `ja` or `en`. `page`: the page to open at (`--ei page 3`).
