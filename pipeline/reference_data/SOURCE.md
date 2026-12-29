# Reference data

Medicine reference data for the pipeline. The source is an extract of the Ontario Drug Benefit formulary.

The XML records these values in its opening tags:

| Field | Value |
|---|---|
| `extract createDate` | 2026-03-30 |
| `formulary edition` | 4343 |
| `formulary updateVer` | P |
| `formulary formularyDate` | 2026-03-31 |
| `formulary createDate` | 2026-03-30 |

## Files

| File | What it is | Written by | Read by |
|---|---|---|---|
| `formulary.xml` | The formulary extract | (source) | notebook 00 |
| `ontario_formulary_flat.csv` (not included) | One row per drug product, 8,553 rows | notebook 00 | nothing in the pipeline |
| `ontario_medicine_candidates.csv` (not included) | Shortlist, 1,390 rows | notebook 00 | nothing in the pipeline |
| `medicine_list.csv` | The 58 medicines that notebook 01 loads | an earlier prototype (not included), plus 2 rows added by hand | notebook 01 |

## How the files are derived

**XML to flat CSV (notebook 00).** The notebook walks the formulary hierarchy (therapeutic class, subclass, generic name, group, strength and form, drug product). It writes one row per product and looks up each manufacturer name from the manufacturer list.

**Flat CSV to candidates (notebook 00).** Rows are sorted by generic name and price. The cheapest priced row is kept for each pair of generic name and dosage form, giving 1,390 rows.

**Candidates to the first 56 medicines.** This step is not part of the pipeline. An April 2026 prototype built the file from the same candidates list, and it is kept here as a fixed input. It holds 16 medicines matched to the prescription text used in that prototype, and 40 others sampled at random (seed 42) after a keyword filter on product name and form, such as "injection" and "dialysis". `StockQuantity` values are randomly generated, and so is the price of Flexeril (cyclobenzaprine), because the formulary has none.

**The last 2 medicines.** Notebook 06 also prescribes ketorolac and ferrous sulfate, which were not among the 56. They were added by hand in December 2026, so that every prescription can be matched to a medicine.

- **Ketorolac** is the formulary's own 10 mg tablet, Apo-Ketorolac.
- **Ferrous sulfate** is a made-up entry. The formulary only has a liquid, so the 300 mg tablet, its price of $0.15 and the manufacturer "Generic" do not come from it.
- Both stock quantities are made up.

Running notebook 00 creates the two CSV files marked "not included" above. It does not change `medicine_list.csv`, so it does not change which medicines are loaded.

The 9-digit numbers in `formulary.xml` and the flat CSV are drug classification codes.

## Licence

Contains information licensed under the Open Government Licence – Ontario. Source: https://data.ontario.ca/dataset/ontario-drug-benefit-formulary-comparative-drug-index-formularycdi
