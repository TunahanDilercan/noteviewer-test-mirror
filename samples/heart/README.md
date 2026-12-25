# The heart note

One interactive note, many languages: turn the heart, cut it open, tap a part, watch the blood flow, answer eight
questions on the heart itself. A single file of 1.9 MB that needs no internet. `samples/showcase/11-kalp-3b.html` is the
Turkish build. The other languages are not kept in the repository; they are built when needed.

| Task | Command (from the repository root) |
|---|---|
| Build every language | `python -I -X utf8 samples/heart/build_all.py FOLDER [LANGUAGE...]` |
| Check the texts | `python -I -X utf8 samples/heart/texts.py` |
| Look for text that is cut or lies on the heart, four screen sizes | `node samples/heart/look.mjs FOLDER [PICTURES] [LANGUAGE...]` |
| Rebuild the Turkish one | `python -I -X utf8 samples/heart/build.py samples/showcase/11-kalp-3b.html tr OUT.html` |

**New language:** copy `texts/en.txt` (70 lines, fixed order), translate, run the three checks. The pictures hold no words.

**Machine-written.** The texts were written by an AI in all 45 languages. No native speaker and no doctor has read them. The names of
the parts were compared with the article titles of Wikipedia in each language, where there is one.

## The model

BodyParts3D 4.0 (`partof_BP3D_4.0_obj_99.zip`, `partof_element_parts.txt`), © The Database Center for Life Science, CC Attribution 4.0
International. It is downloaded, not kept here. The credit at the end of the note must stay.

| Order | File | What it does |
|---|---|---|
| 1 | `parts.py` | Picks the parts of the heart |
| 2 | `model.py` | Blender 5.3: builds the walls of the ventricles from the chambers, saves the outer and the cut model |
| 3 | `turn.py` | Blender: draws the picture and the part map of every angle (36 outside, 15 cut) |
| 4 | `frames.py` | Crops, makes WebP, one JSON |
| 5 | `build.py` | `template.html` + `texts/` + pictures = the note |

- The model has no ventricle walls, only the space inside. They were built 9.5 mm (left) and 3 mm (right) thick.
- The two ventricles are opened in two planes; one plane does not show all four chambers. The note says so.
- Planes for `model.py`: `0.1,-1,-0.12,25,-121,1212` and `0.35,-1,0.1,25,-142,1212`, margin of the septum 12.

## Where the facts come from

Checked on 26 December 2026 in peer-reviewed articles (read through Europe PMC) and in the OpenStax textbook, chapter 19.1.

| Statement in the note | Source |
|---|---|
| Right atrium takes both venae cavae and the coronary sinus | PMC7121118 |
| Tricuspid valve: "usually" three leaflets (four are common too) | AHA statement 10.1161/CIR.0000000000001232, PMC8469874 |
| Mitral valve two leaflets; the aortic and pulmonary valves three cusps | PMC7121118, PMC6172585 |
| Right ventricle: thinner wall, most of the front surface | PMC12550912, PMC12712150, PMC5976986 |
| Left ventricle: thickest wall, forms the apex | PMC12550912, PMC10593278, PMC10775813 |
| Left atrium lies at the back | PMC9410416, PMC10682663 |
| "Usually" four pulmonary veins (71 % in one study) | PMC4715466 |
| Coronary arteries start just above the aortic valve | PMC6172585, PMC7121118 |
| Most blood of the heart's own veins returns through the coronary sinus | PMC12861964, PMC7121118 |
| Papillary muscles do not open the valve, they keep it from turning over | PMC8975613 |
| Most heart attacks come from a blocked coronary artery | PMC13878099, PMC13732693 |
