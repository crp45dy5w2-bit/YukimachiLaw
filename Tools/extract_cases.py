# 判例データセット（CC0、github.com/japanese-law-analysis/data_set）の tar.gz から、
# 索引づくりに要るところだけを抜き出す（判決の本文は入れない）。
# 使い方: python3 -I Tools/extract_cases.py data_set.tar.gz cases.jsonl
# 圧縮ファイルはほどかずに、先頭から順に読む。
import collections
import json
import sys
import tarfile

KEEP = ["trial_type", "date", "case_number", "case_name", "court_name", "result_type", "result", "article_info",
        "original_court_name", "original_case_number", "gist", "case_gist", "ref_law", "lawsuit_id", "right_type", "lawsuit_type", "field"]
seen, other, bad = collections.Counter(), collections.Counter(), 0
with tarfile.open(sys.argv[1], "r|gz") as tar, open(sys.argv[2], "w", encoding="utf-8") as out:
    for m in tar:
        p = m.name.split("/", 1)[-1]
        if not (m.isfile() and p.startswith("precedent/") and p.endswith(".json")) or p.endswith("list.json"):
            continue
        try:
            d = json.load(tar.extractfile(m))
            row = {k: d[k] for k in KEEP if d.get(k)}
            row["lawsuit_id"] = str(int(d["lawsuit_id"]))
        except (ValueError, KeyError, TypeError):
            bad += 1
            continue
        seen.update(row.keys())
        other.update(k for k in d if k not in KEEP)
        out.write(json.dumps(row, ensure_ascii=False) + "\n")
print("読めなかった:", bad)
print("入っていた項目:", dict(seen))
print("入れなかった項目:", dict(other))
