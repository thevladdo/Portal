# Third-party material

The [license of Portal](LICENSE) and its [additional permissions](ADDITIONAL-PERMISSIONS.md) do not cover the material on this page. It belongs to others and keeps its own terms. Where those terms give you more rights than Portal's license, nothing in Portal's license takes them away.

## OpenStreetMap

© [OpenStreetMap contributors](https://www.openstreetmap.org/copyright). The data is available under the [Open Database License (ODbL) 1.0](https://opendatacommons.org/licenses/odbl/1-0/).

| File | What comes from OpenStreetMap |
| --- | --- |
| `Data/Routes.geojson` | The whole file is a database derived from OpenStreetMap, built by `Tools/routes.py`. It is available under the ODbL 1.0. |
| `Portal/Resources/RouteCatalog.json` | The same sections in the format the app reads, plus the device count of the census. It is available under the ODbL 1.0. |

You may copy, change and share these two files under the ODbL, commercially too, as long as you credit OpenStreetMap and the sources below and keep databases derived from them under the same license.

## Census of speed-enforcement devices

Source: Ministero delle Infrastrutture e dei Trasporti, the Italian Ministry of Infrastructure and Transport, [velox.mit.gov.it](https://velox.mit.gov.it/dispositivi).

Portal takes from it the number of devices of each system, and the names and kilometre points of the Tutor, SICVe and Vergilius sections. The census page states no license. Under article 52, paragraph 2, of the Italian [Digital Administration Code](https://www.normattiva.it/uri-res/N2Ls?urn:nir:stato:decreto.legislativo:2005-03-07;82~art52), data that public bodies publish without a license counts as open data, personal data excepted.

## Register of fuel stations

Source: Ministero delle Imprese e del Made in Italy, the Italian Ministry of Enterprises and Made in Italy, [Anagrafica degli impianti attivi](https://www.mimit.gov.it/it/open-data/elenco-dataset/carburanti-prezzi-praticati-e-anagrafica-degli-impianti), under the [Italian Open Data License (IODL) 2.0](https://www.dati.gov.it/content/italian-open-data-license-v20).

`Tools/routes.py` uses the kilometre and position of motorway stations to work out where some gantries are. No station appears in the files above.

## README images

The phone frames in `docs/images` come from [Shots](https://shots.so) and are subject to its [terms](https://shots.so/terms). The text in `social-preview.jpg` is set in [Archivo](https://fonts.google.com/specimen/Archivo), and the text in `banner.svg` in [Geist](https://github.com/vercel/geist-font), both under the [SIL Open Font License](https://openfontlicense.org). The screens inside them are Portal's and fall under Portal's license.
