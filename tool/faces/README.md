# Avatar parts

Renders `assets/face`: every part of the avatar, alone, in two flat tones of grey on a transparent ground, with what
lies in front of it cut out. The app colours each part and lays them on each other, and draws the closed eyes and the
mouth itself (`lib/ui/face.dart`).

`a-` is the narrow shape, `b-` the broad one. The figure is the one of the exercise data (MIT), standing at the start
of the squat. The hair, beards, head coverings, glasses and hearing aid are worked out over its head in `parts.ts`
and are ours.

Needs what `tool/thumbs` needs and the upstream clone at the same commit. Run from the repository root:

```sh
npm ci --prefix tool/thumbs
node tool/faces/render.mjs ../upstream
```

Look over the pictures after any change. A new kind of part is also a new letter: add it at the end of its list in
`lib/ui/face.dart`, never in between. The service only checks the shape of the code.
