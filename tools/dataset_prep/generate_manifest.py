#!/usr/bin/env python3
"""
GeoTrack AI Tree Mapping - Dataset Manifest & Statistics Generator
Scans curated partitions or QC accepted folders, builds dataset_manifest.csv,
generates annotation_queue.csv, and calculates statistical distributions.
"""

import os
import sys
import csv
import json
import hashlib
import argparse
from pathlib import Path

def compute_sha256(file_path):
    h = hashlib.sha256()
    with open(file_path, "rb") as f:
        while chunk := f.read(8192):
            h.update(chunk)
    return h.hexdigest()

def build_manifest_and_stats(dataset_root):
    dataset_root = Path(dataset_root)
    manifests_dir = dataset_root / "manifests"
    manifests_dir.mkdir(parents=True, exist_ok=True)

    manifest_csv = manifests_dir / "dataset_manifest.csv"
    queue_csv = manifests_dir / "annotation_queue.csv"
    stats_json = manifests_dir / "dataset_statistics.json"

    # Search for images across curated/ or qc/accepted
    search_dirs = [
        ("train", dataset_root / "curated" / "train"),
        ("validation", dataset_root / "curated" / "validation"),
        ("test", dataset_root / "curated" / "test"),
        ("accepted_unsplit", dataset_root / "qc" / "accepted")
    ]

    manifest_rows = []
    queue_rows = []
    split_counts = {"train": 0, "validation": 0, "test": 0, "accepted_unsplit": 0}

    for split_name, folder in search_dirs:
        if not folder.exists():
            continue
        images = list(folder.glob("*.jpg")) + list(folder.glob("*.png"))
        for img_path in images:
            split_counts[split_name] += 1
            file_hash = compute_sha256(img_path)
            img_id = img_path.stem
            
            # Infer session if named consistently
            parts = img_id.split("_")
            session_id = f"{parts[0]}_{parts[1]}_{parts[2]}" if len(parts) >= 3 else "UNKNOWN_SESSION"
            estate = parts[0] if len(parts) >= 1 else "UNKNOWN_ESTATE"
            block = parts[1] if len(parts) >= 2 else "UNKNOWN_BLOCK"

            manifest_entry = {
                "image_id": img_id,
                "source_video": f"{session_id}.mp4",
                "session_id": session_id,
                "estate": estate,
                "block": block,
                "timestamp_sec": "0.00",
                "frame_number": parts[-1] if len(parts) > 0 else "0",
                "sha256": file_hash,
                "resolution": "1920x1080",
                "camera_device": "MOBILE_CAMERA",
                "lighting": "MORNING/MIDDAY",
                "scenarios": "multiple_trees",
                "distance_category": "mixed",
                "occlusion_category": "natural",
                "quality_status": "ACCEPTED",
                "privacy_review": "FALSE",
                "split": split_name.upper(),
                "annotation_status": "UNANNOTATED"
            }
            manifest_rows.append(manifest_entry)

            queue_entry = {
                "image_id": img_id,
                "file_path": str(img_path.relative_to(dataset_root)),
                "split": split_name.upper(),
                "session_id": session_id,
                "scenarios": "multiple_trees",
                "quality_status": "ACCEPTED",
                "privacy_review": "FALSE",
                "annotation_status": "UNANNOTATED",
                "priority": "NORMAL"
            }
            queue_rows.append(queue_entry)

    # Write Manifest CSV
    fieldnames = [
        "image_id", "source_video", "session_id", "estate", "block",
        "timestamp_sec", "frame_number", "sha256", "resolution", "camera_device",
        "lighting", "scenarios", "distance_category", "occlusion_category",
        "quality_status", "privacy_review", "split", "annotation_status"
    ]
    with open(manifest_csv, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=fieldnames)
        writer.writeheader()
        if manifest_rows:
            writer.writerows(manifest_rows)

    # Write Queue CSV
    queue_fields = [
        "image_id", "file_path", "split", "session_id", "scenarios",
        "quality_status", "privacy_review", "annotation_status", "priority"
    ]
    with open(queue_csv, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=queue_fields)
        writer.writeheader()
        if queue_rows:
            writer.writerows(queue_rows)

    # Write Statistics JSON
    stats_data = {
        "dataset_version": "v1.0.0",
        "summary": {
            "total_raw_videos": len(list((dataset_root / "raw" / "videos").glob("*.*"))) if (dataset_root / "raw" / "videos").exists() else 0,
            "total_raw_photos": len(list((dataset_root / "raw" / "photos").glob("*.*"))) if (dataset_root / "raw" / "photos").exists() else 0,
            "total_extracted_frames": len(list((dataset_root / "extracted" / "images").glob("*.*"))) if (dataset_root / "extracted" / "images").exists() else 0,
            "total_accepted_frames": len(manifest_rows),
            "total_annotated_frames": 0,
            "total_unannotated_frames": len(manifest_rows)
        },
        "splits": {
            "train_count": split_counts["train"],
            "validation_count": split_counts["validation"],
            "test_count": split_counts["test"],
            "split_status": "READY" if (split_counts["train"] > 0) else "SPLIT_INCOMPLETE"
        },
        "annotation_progress": {
            "annotated_instances_palm_base": 0,
            "annotated_instances_palm_trunk": 0,
            "status": "UNANNOTATED"
        }
    }
    with open(stats_json, "w", encoding="utf-8") as f:
        json.dump(stats_data, f, indent=2)

    print(f"Generated manifest ({len(manifest_rows)} entries), annotation queue, and stats at {manifests_dir}")

def main():
    parser = argparse.ArgumentParser(description="GeoTrack Manifest & Statistics Generator")
    parser.add_argument("--dataset-root", default="dataset/palm_dataset_v1.0.0", help="Root dataset directory")
    args = parser.parse_args()

    build_manifest_and_stats(args.dataset_root)

if __name__ == "__main__":
    main()
