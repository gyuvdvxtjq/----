"""Guardian API crawler.

Collects Apple, Google, and Meta news articles and stores them in MongoDB Atlas.
Supports both a full crawl and yearly supplement batches to work around the
Guardian API 10,000-results-per-query limit.

Usage:
    pip install requests pymongo python-dotenv
    python guardian_crawler.py
    python guardian_crawler.py --supplement
    python guardian_crawler.py --all
"""

import os
import time
import logging
import argparse
from datetime import datetime, timezone
from typing import Generator

import requests
from pymongo import MongoClient, UpdateOne
from pymongo.collection import Collection
from dotenv import load_dotenv

load_dotenv()

GUARDIAN_API_KEY: str = os.getenv("GUARDIAN_API_KEY", "")
MONGO_URI: str        = os.getenv("MONGO_URI", "")
DB_NAME: str          = os.getenv("MONGODB_DATABASE", "guardian_sentiment")

COL_APPLE  = os.getenv("MONGODB_COL_APPLE",  "apple_news")
COL_GOOGLE = os.getenv("MONGODB_COL_GOOGLE", "google_news")
COL_META   = os.getenv("MONGODB_COL_META",   "meta_news")

COMPANIES: dict[str, str] = {
    COL_APPLE:  "Apple AND (iPhone OR iPad OR Mac OR Tim Cook OR Apple Inc OR App Store OR iOS)",
    COL_GOOGLE: "Google AND (Alphabet OR Android OR YouTube OR Sundar Pichai OR Google Search OR Gmail OR Chrome)",
    COL_META:   "Meta AND (Facebook OR Instagram OR WhatsApp OR Mark Zuckerberg OR Metaverse OR Meta Platforms)",
}

GUARDIAN_ENDPOINT = "https://content.guardianapis.com/search"

PAGE_SIZE     = 200
REQUEST_DELAY = 0.5
MAX_RETRIES   = 3
RETRY_DELAY   = 5

SUPPLEMENT_YEARS = ["2016", "2017", "2018", "2019"]

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    datefmt="%Y-%m-%d %H:%M:%S",
)
log = logging.getLogger(__name__)


def fetch_articles(
    keyword: str,
    from_date: str,
    to_date: str,
) -> Generator[dict, None, None]:
    """Fetch Guardian API results page by page."""
    session = requests.Session()
    session.headers.update({"User-Agent": "SentimentMonitor/1.0"})

    page = 1
    while True:
        params = {
            "q": keyword,
            "api-key": GUARDIAN_API_KEY,
            "page-size": PAGE_SIZE,
            "page": page,
            "from-date": from_date,
            "to-date": to_date,
            "show-fields": "headline,bodyText,trailText,byline,wordcount",
            "show-tags": "keyword",
            "order-by": "newest",
        }

        resp = None
        for attempt in range(1, MAX_RETRIES + 1):
            try:
                resp = session.get(GUARDIAN_ENDPOINT, params=params, timeout=30)
                resp.raise_for_status()
                break
            except requests.RequestException as exc:
                log.warning(
                    "Request failed (keyword=%s, page=%d, attempt=%d/%d): %s",
                    keyword.split()[0], page, attempt, MAX_RETRIES, exc,
                )
                if attempt < MAX_RETRIES:
                    time.sleep(RETRY_DELAY)
                else:
                    log.error("Page %d reached the maximum retry count and will be skipped", page)
                    return

        try:
            data = resp.json().get("response", {})
        except ValueError as exc:
            log.error("Failed to parse JSON (keyword=%s, page=%d): %s",
                      keyword.split()[0], page, exc)
            return

        status = data.get("status", "")
        if status != "ok":
            log.error("API returned a non-ok status (keyword=%s, page=%d): status=%s",
                      keyword.split()[0], page, status)
            return

        results    = data.get("results", [])
        total_pages = data.get("pages", 1)

        log.info("keyword=%-10s  page=%3d/%d  articles=%d",
                 keyword.split()[0], page, total_pages, len(results))

        yield from results

        if page >= total_pages:
            break

        page += 1
        time.sleep(REQUEST_DELAY)


def result_to_doc(result: dict, company: str) -> dict:
    """Convert a Guardian API result into a MongoDB document."""
    fields = result.get("fields", {})
    tags   = result.get("tags", [])
    return {
        "_id":          result["id"],
        "company":      company,
        "web_url":      result.get("webUrl"),
        "section_id":   result.get("sectionId"),
        "section_name": result.get("sectionName"),
        "published_at": result.get("webPublicationDate"),
        "headline":     fields.get("headline"),
        "trail_text":   fields.get("trailText"),
        "body_text":    fields.get("bodyText"),
        "byline":       fields.get("byline"),
        "word_count":   int(fields.get("wordcount") or 0),
        "keywords":     [t["webTitle"] for t in tags if t.get("type") == "keyword"],
        "sentiment":    None,
        "crawled_at":   datetime.now(timezone.utc).isoformat(),
    }


def upsert_docs(collection: Collection, docs: list[dict]) -> tuple[int, int]:
    """Bulk upsert documents and return `(inserted, skipped)`.

    `inserted` is the number of newly inserted documents.
    `skipped` is the number of matched documents that already existed.
    """
    if not docs:
        return 0, 0
    ops = [
        UpdateOne({"_id": doc["_id"]}, {"$setOnInsert": doc}, upsert=True)
        for doc in docs
    ]
    result  = collection.bulk_write(ops, ordered=False)
    return result.upserted_count, result.matched_count


def crawl(
    collection: Collection,
    keyword: str,
    from_date: str,
    to_date: str,
    label: str = "",
) -> int:
    """Run a full crawl for one keyword and date range."""
    collection_name = collection.name
    collection.create_index("published_at")
    collection.create_index("company")
    collection.create_index("sentiment")

    tag = label or f"{keyword.split()[0]} {from_date[:4]}"
    batch: list[dict] = []
    inserted = skipped = 0
    BATCH_SIZE = 200

    for result in fetch_articles(keyword, from_date, to_date):
        doc = result_to_doc(result, collection_name)
        batch.append(doc)
        if len(batch) >= BATCH_SIZE:
            ins, skp = upsert_docs(collection, batch)
            inserted += ins
            skipped  += skp
            batch.clear()

    if batch:
        ins, skp = upsert_docs(collection, batch)
        inserted += ins
        skipped  += skp

    log.info("%s completed: inserted %d, skipped %d existing articles", tag, inserted, skipped)
    return inserted


def main() -> None:
    parser = argparse.ArgumentParser(description="Guardian news crawler")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--supplement", action="store_true",
                       help="Run only the yearly supplement crawl for 2016-2019")
    group.add_argument("--all", action="store_true",
                       help="Run both the full crawl and yearly supplement batches")
    args = parser.parse_args()

    if not GUARDIAN_API_KEY:
        log.error("GUARDIAN_API_KEY is not configured. Check the .env file.")
        return
    if not MONGO_URI:
        log.error("MONGO_URI is not configured. Check the .env file.")
        return

    client = MongoClient(MONGO_URI)
    db     = client[DB_NAME]
    today  = datetime.now(timezone.utc).strftime("%Y-%m-%d")

    if not args.supplement:
        log.info("===== Full crawl started =====")
        for col_name, keyword in COMPANIES.items():
            crawl(
                collection=db[col_name],
                keyword=keyword,
                from_date="2016-01-01",
                to_date=today,
                label=f"{keyword.split()[0]} full",
            )

    if args.supplement or args.all:
        log.info("===== Supplement crawl started =====")
        total_new = 0
        for col_name, keyword in COMPANIES.items():
            for year in SUPPLEMENT_YEARS:
                new = crawl(
                    collection=db[col_name],
                    keyword=keyword,
                    from_date=f"{year}-01-01",
                    to_date=f"{year}-12-31",
                    label=f"{keyword.split()[0]} {year}",
                )
                total_new += new
        log.info("Supplement crawl completed: inserted %d articles in total", total_new)

    client.close()
    log.info("All crawl tasks completed.")


if __name__ == "__main__":
    main()
