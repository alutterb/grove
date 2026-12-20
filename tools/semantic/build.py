"""Rebuild editor search from unmodified WordNet 3.1 data files.

See docs/SEMANTIC.md for inputs. Never uses a project or its benchmark labels.
"""
from collections import Counter
import hashlib
from pathlib import Path
import re
import sys

import numpy as np
from scipy import sparse

STOP = set("""
the and but with from use used for that this one two three which its are his
her you him often esp usually also more less than have has any other another
being may not who when what such into over under after before only some all
where example something someone people particular very between can etc same
like having especially way without kind type made part person form make about
""".split())


def read(directory):
    records = {}
    for part in ("noun", "verb", "adj", "adv"):
        path = directory / ("data." + part)
        with path.open(encoding="utf8") as handle:
            notice = [next(handle)[4:].strip() for _ in range(29)]
            if not any("WordNet 3.1 Copyright 2011" in line for line in notice):
                raise ValueError("Expected a WordNet 3.1 database with its original notice")
            for line in handle:
                head, gloss = line.split("|", 1)
                data = head.split()
                end = 4 + int(data[3], 16) * 2
                words = set()
                for entry in data[4:end:2]:
                    word = entry.partition("(")[0]
                    if re.fullmatch("[a-z]{3,26}", word) and word not in STOP:
                        words.add(word)
                links = {}
                for pos in range(end+1, end+1+4*int(data[end]), 4):
                    kind, offset, category, _ = data[pos:pos+4]
                    if kind in ("@", "~", "#m", "#s", "#p", "%m", "%s", "%p", "&", "+", "*", "="):
                        links[category, offset] = 0.45 if kind in ("&", "+", "=") else 0.28
                context = set(re.findall(r"[a-z]{3,26}", gloss.partition(";")[0].lower())) - STOP
                records[part[0], data[0]] = words, links, context
    return records, "\n".join(notice) + "\n"


def root(word, vocabulary):
    if word in vocabulary:
        return word
    for suffix, ending in (("ies", "y"), ("s", ""), ("ed", ""), ("ing", ""), ("ed", "e"), ("ing", "e"), ("es", "")):
        if word.endswith(suffix):
            base = word[:-len(suffix)] + ending
            if base in vocabulary:
                return base
    return None


def matrix(triples, shape):
    row, col, data = zip(*triples)
    return sparse.csr_matrix((data, (row, col)), shape=shape, dtype=np.float64)


def priors(directory):
    # WordNet sense frequencies reduce collisions from infrequent senses.
    # Adjectives (3) and satellite adjectives (5) share one database.
    parts = {"1": "n", "2": "v", "3": "a", "4": "r", "5": "a"}
    result = {}
    with (directory / "index.sense").open(encoding="utf8") as index:
        for line in index:
            entry, offset, rank, count = line.split()
            word, category = entry.split("%", 1)
            if category[0] not in parts:
                continue
            key = (parts[category[0]], offset)
            result[word, key] = (1 + min(int(count), 20))**0.40 / int(rank)**0.5
    return result


def vectors(records, weights):
    # Each coordinate is a concept. A word occupies its senses directly,
    # then diffuses mass onto typed adjacent senses and contexts describing it.
    senses = {key: i for i, key in enumerate(records)}
    terms = {word: i for i, word in enumerate(sorted({w for words, _, _ in records.values() for w in words}))}
    shape = len(terms), len(senses)
    presence = matrix(((terms[w], j, 1) for j, (words, _, _) in enumerate(records.values()) for w in words), shape)
    weighted = matrix(((terms[w], j, weights.get((w, key), 1)) for j, (key, (words, _, _)) in enumerate(records.items()) for w in words), shape)
    graph = matrix(((j, senses[k], value) for j, (_, links, _) in enumerate(records.values())
                    for k, value in links.items() if k in senses), (shape[1], shape[1]))
    contexts = [{root(w, terms) for w in tokens} - {None} for _, _, tokens in records.values()]
    df = Counter(w for words in contexts for w in words)
    gloss = matrix(((terms[w], j, 0.36 * min(1.0, (24/df[w])**0.6))
                    for j, words in enumerate(contexts) for w in sorted(words) if df[w] < 360), shape)
    x = weighted + weighted @ graph + gloss
    unit = sparse.diags(np.asarray(x.multiply(x).sum(axis=1)).ravel()**-0.5) @ x
    return list(terms), unit, presence


def build(directory, output):
    records, notice = read(directory)
    terms, unit, presence = vectors(records, priors(directory))
    print(len(terms), "terms,", len(records), "dimensions", flush=True)
    # Precompute sparse nearest neighbours. Shared senses set a lower bound
    # so ambiguity does not bury synonyms. Ties use Unicode order.
    cosine = unit.T.tocsr()
    direct = presence.T.tocsr()
    with (output / "index.txt").open("w", encoding="utf8", newline="\n") as file:
        for start in range(0, len(terms), 512):
            part = slice(start, start+512)
            shared = presence[part] @ direct
            shared.data[:] = 0.28
            scores = (unit[part] @ cosine).maximum(shared)
            for r in range(scores.shape[0]):
                source = start + r
                indexes = slice(scores.indptr[r], scores.indptr[r+1])
                support = scores.data[indexes]
                ids = scores.indices[indexes]
                keep = (support >= 0.16) & (ids != source)
                ids, support = ids[keep], support[keep]
                order = np.lexsort((ids, -support))[:12]
                if len(order):
                    neighbors = [f"{min(99, round(100 * support[o])):02d}{terms[ids[o]]}" for o in order]
                    file.write(terms[source] + "\t" + " ".join(neighbors) + "\n")
    (output / "LICENSE.txt").write_text(notice, encoding="utf8")
    print(hashlib.sha256((output / "index.txt").read_bytes()).hexdigest())


if __name__ == "__main__":
    build(Path(sys.argv[1]), Path(__file__).resolve().parent)
