# GHair

male_04 finally has hair

![he's happy](preview.gif)

Garry's Mod addon that gives Male_04 real simulated hair and a beard. Only Male_04. If you're not Male_04 you get nothing.

- every Male_04 works: citizen, refugee, medic, playermodels, reskins of him (if the file name still starts with male_04)
- the rebels keep the beanie on so they only get the beard
- 50+ hairstyles, 60+ beards and mustaches, any color
- beard moves with his face when he smiles or talks
- physics, wind, wet hair
- lit by the map, lamps, flashlights and the light tool, casts shadows from lamps and flashlights

## install

Get it on the Workshop or drop this folder into `garrysmod/addons`.

Pick a look in the spawn menu under Utilities > GHair, then left click him with the GHair tool or hold C and right click him. If you play as Male_04 yourself, tick "Use this hairstyle on me".

## how it works

- `groom.lua` grows a bit over 200 guide strands on his head and puts a few thousand ribbons between them
- `sim.lua` moves the guides, every guide is a curve with 3 moving points
- the guides are sent to the gpu as bones and the vertex shader bends the ribbons with them, so the mesh never gets rebuilt
- the pixel shader draws the strands on the ribbons and does the lighting
- `face.lua` reads the flexes out of the .mdl and .vvd so the beard follows the mouth
- `sources.lua` finds the lights around him, `lights.lua` boils them down to 3 plus some soft light

Works on normal DX9 and on shaderapidx12. Linux and mac can't use the shader, so they get a slower lua version without shadows.

If you change `src/strandhair4.hlsl` run `python src/build.py` after.
