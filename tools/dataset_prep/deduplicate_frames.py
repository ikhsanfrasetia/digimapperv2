#!/usr/bin/env python3
"""
GeoTrack AI Tree Mapping - Perceptual Image Deduplicator
Computes perceptual hash (dHash) to filter out redundant near-identical consecutive frames
while preserving legitimate variations (tree movement, angle shift, distance changes).
"""

import os
import sys
import json
import argparse
import shutil
from pathlib import Path

def compute_dhash(image_path, hash_size=8):
    """
    Computes difference hash (dHash) for an image.
    Uses PIL / Pillow.
    """
    try:
        from PIL import Image
    except ImportError:
        print("ERROR: Pillow is required for deduplication. Run: pip install pillow")
        return None

    try:
        with Image.open(image_path) as img:
            # Convert to grayscale and resize to (hash_size + 1, hash_size)
            resized = img.convert("L").resize((hash_size + 1, hash_size), Image.Resampling.BILINEAR)
            pixels = list(resized.getdata())

            # Compare adjacent pixels
            diff = []
            for row in range(hash_size):
                for col in range(hash_size):
                    left = pixels[row * (hash_size + 1) + col]
                    right = pixels[row * (hash_size + 1) + col + 1]
                    diff.append(left > right)

            # Convert boolean array to hex string
            decimal_value = 0
            for index, value in enumerate(diff):
                if value:
                    decimal_value += 2 ** index
            return f"{decimal_value:016x}"
    except Exception as e:
        print(f"Warning: Could not process {image_path}: {e}")
        return None

def hamming_distance(hash1, hash2):
    """Computes Hamming distance between two hex hashes."""
    if not hash1 or not hash2 or len(hash1) != len(hash2):
        return 64
    x = int(hash1, 16) ^ int(hash2, 16)
    return bin(x).count("1")

def deduplicate_directory(input_dir, output_dir, max_hamming_dist=4):
    """
    Scans input_dir, computes dHash, and filters out images whose Hamming distance
    to the preceding accepted frame is <= max_hamming_dist.
    """
    input_dir = Path(input_dir)
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)

    images = sorted(list(input_dir.glob("*.jpg")) + list(input_dir.glob("*.png")))
    if not images:
        print(f"No images found in {input_dir}")
        return 0, 0

    print(f"Deduplicating {len(images)} images with max Hamming distance threshold = {max_hamming_dist}...")

    accepted = []
    discarded = []
    last_accepted_hash = None

    for img_path in images:
        curr_hash = compute_dhash(img_path)
        if curr_hash is None:
            continue

        if last_accepted_hash is None:
            # First image is always accepted
            accepted.append((img_path, curr_hash))
            shutil.copy2(img_path, output_dir / img_path.name)
            last_accepted_hash = curr_hash
        else:
            dist = hamming_distance(curr_hash, last_accepted_hash)
            if dist > max_hamming_dist:
                accepted.append((img_path, curr_hash))
                shutil.copy2(img_path, output_dir / img_path.name)
                last_accepted_hash = curr_hash
            else:
                discarded.append((img_path, curr_hash, dist))

    print(f"Deduplication complete: {len(accepted)} accepted, {len(discarded)} duplicate frames removed.")
    return len(accepted), len(discarded)

def main():
    parser = argparse.ArgumentParser(description="GeoTrack Perceptual Image Deduplicator")
    parser.add_argument("--input-dir", default="dataset/palm_dataset_v1.0.0/extracted/images", help="Input images folder")
    parser.add_argument("--output-dir", default="dataset/palm_dataset_v1.0.0/deduplicated/images", help="Output deduplicated folder")
    parser.add_argument("--threshold", type=int, default=4, help="Max Hamming distance to consider duplicate (default: 4)")
    args = parser.parse_args()

    deduplicate_directory(args.input_dir, args.output_dir, args.threshold)

if __name__ == "__main__":
    main()
