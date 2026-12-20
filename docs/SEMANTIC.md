# Finding facts by meaning

In a fresh Grove project, paste the following into **English** and review the proposed changes.

```text
Add an actor named Kai at (1, 1)
Add a sign named Depot at (-2, 0)
Set the text of Depot to "Kai keeps kerosene on clear mornings."
Record fact sunrise: Kai's stock is "kerosene" from props.depot.text on branch clear from day 1 to day 6
```

After applying, enter `Find facts about fuel on branch clear on day 5` by itself. The match `meaning · fuel → kerosene` explains why the fact surfaced. Follow the source to the Depot sign. Change the day to 7 and the fact drops out. Across multiple branches, remove the branch clause to compare accounts. A named branch also includes shared facts.

A match is a lead. Check its source before acting. Editing the sign marks the claim stale until reviewed. The [fact guide](LORE.md) covers confirmation, repair, and intentionally unreliable text. Search never changes the world.

## What runs locally

- The query retrieves the exact IDs, tokens, aliases and concept groups already supported by Grove. Semantic scoring adds related English words for fields and values. Names, paths and IDs stay literal. Add aliases for invented vocabulary, unusual spellings and other languages.
- The included [builder](../tools/semantic/build.py) projects words into 117,773 sparse sense coordinates from WordNet 3.1. A coordinate can receive weight from a sense, a typed neighboring sense or a defining context. Sense frequency and rank favor common meanings. Frequent definition words have lower weight.
- Each vector is normalized. For each term, retain up to 12 neighbors with cosine similarity of at least 0.16, giving shared senses a minimum score of 0.28. The text index stores two-digit scores as hundredths, capped at 99, followed by the neighbor word. It has 60,608 searchable rows and takes 4,675,844 bytes.
- At query time, Godot looks up up to 48 unique tokens by binary search. It tries simple English suffixes for words missing from the index. For each query word and candidate, the best semantic alignment contributes 0.75 times its stored similarity times inverse document frequency. The highest contributing pair appears in the result. Branch and inclusive day filters precede the result limit. Exact ID, selected-record and timeline lookups still work.
- The search index loads on first use, requires no model service and stays out of exported game packs. If the file is absent, lexical lookup continues. The fact context helper accepts optional branch and day arguments. Without them, results may include incompatible accounts and carry their original scope and stale markers.

This is term-level retrieval. It can confuse different senses of a word, miss related concepts beyond the stored neighbors and return partial matches. It cannot reliably interpret negation, reason over long passages, or detect arbitrary contradictions in prose.

## Replaying the evidence

Run `python3 tools/verify.py --only semantic_test --report /tmp/grove-semantic.json` from the project root. The report contains each miss, the identified faults and the repair result. Run `python3 tools/verify.py --only lore_test` for the earlier alias, ranking and consistency checks.

The [test](../tests/semantic_test.gd) builds a synthetic 100 × 100 grid of role and object pairs in 10,000 separate authored records, plus four scoped claims. Every grid entry has a matching source field. Each clue separately matches 99 other grid entries. The test compares the same index with and without semantic scoring. No aliases are planted. Questions and target answers use different words.

| Probe set | Lexical hit in top 5 | Semantic first | Semantic hit in top 5 | Mean reciprocal rank at 5 |
| --- | ---: | ---: | ---: | ---: |
| 32 designed two-clue questions | 0 | 22 | 24 | 0.719 |
| All 1,024 combinations of the same clues | 0 | 698 | 732 | 0.698 |

The second row includes the first. These are regression probes designed with knowledge of the vocabulary. They measure related concepts as well as synonyms. They do not estimate accuracy on independently authored campaigns. The 32 questions include eight top-five misses involving educator and flower, driver and wheel, baker and bread, astronomer and comet, farmer and harvest, author and novel, florist and bouquet, and reporter and photograph. For instance, the educator probe competes with 100 records that literally contain “flower”. Each query has one designated result. Reciprocal rank contributes zero when it falls outside the first five.

The same campaign then grows to 10,006 facts. Searching for `Kai fuel` on day 5 of the clear branch finds two competing accounts. Grove locates the conflict on days 4–6, the stale Depot source, and an obsolete sign binding. A reviewed English proposal corrects the conflicting record, confirms both sources, and updates the binding. Three warnings become zero. A deliberate lie, its protected text, the fog branch, and the future interval survive unchanged.

## Rebuilding the bundled index

Ordinary use needs only the supplied project. For regeneration, use Python 3.12 with NumPy 2.3.5 and SciPy 1.17.0, plus npm to fetch the public database archive. The builder reads the original database and does not access game projects or the regression probes. Keep the [WordNet notice and disclaimer](../tools/semantic/LICENSE.txt) with the index.

```bash
project="$PWD"
work=$(mktemp -d)
cd "$work"
npm pack wordnet-db@3.1.14 --ignore-scripts
echo '9b93831ae01771d02f360c1ebf3fe415ed2426a31f2201cb0943025c7403e79a  wordnet-db-3.1.14.tgz' | sha256sum -c -
tar -xzf wordnet-db-3.1.14.tgz
python3 "$project/tools/semantic/build.py" "$work/package/dict"
```

The SHA-256 of the reproduced index is `f6c9a0dcb41572ba1aba7b9ca344398ad84ac3b43598b6e07dbaf2cbb7d2bb81`. The database notice is extracted from the WordNet 3.1 data headers.
