#!/usr/bin/env python3
"""
GeoTrack AI Tree Mapping - Dataset Quality Control (QC) Processor
Performs automated image validation (integrity, blur score via Laplacian variance, extreme darkness/overexposure)
and sorts images into accepted, rejected, and review categories.
"""

import os
import sys
import json
import shutil
import argparse
from pathlib import Path

def assess_image_quality(image_path, blur_threshold=40.0, dark_threshold=15.0, bright_threshold=245.0):
    """
    Evaluates image quality metrics:
    - Laplacian variance (blur detection)
    - Mean luminance (over/underexposure detection)
    """
    try:
        import cv2
        import numpy as np
    except ImportError:
        print("ERROR: OpenCV and NumPy are required for QC processing. Run: pip install opencv-python numpy")
        return "ERROR", {}

    img = cv2.imread(str(image_path))
    if img is None:
        return "REJECT", {"reason": "corrupted_file"}

    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    
    # Calculate Laplacian variance
    lap_var = cv2.Laplacian(gray, cv2.CV_64F).var()
    
    # Calculate luminance statistics
    mean_lum = float(np.mean(gray))
    std_lum = float(np.std(gray))

    metrics = {
        "blur_score": round(lap_var, 2),
        "mean_luminance": round(mean_lum, 2),
        "std_luminance": round(std_lum, 2),
    }

    if lap_var < blur_threshold:
        return "REJECT", {**metrics, "reason": "extreme_motion_blur"}
    elif mean_lum < dark_threshold:
        return "REJECT", {**metrics, "reason": "severe_underexposure"}
    elif mean_lum > bright_threshold:
        return "REJECT", {**metrics, "reason": "severe_overexposure"}
    elif lap_var < (blur_threshold * 1.5) or mean_lum < (dark_threshold * 2):
        return "REVIEW", {**metrics, "reason": "marginal_visibility"}
    else:
        return "KEEP", metrics

def process_qc_directory(input_dir, qc_base_dir):
    """
    Processes all images in input_dir and categorizes them into qc_base_dir/(accepted|rejected|review).
    """
    input_dir = Path(input_dir)
    qc_base_dir = Path(qc_base_dir)
    
    accepted_dir = qc_base_dir / "accepted"
    rejected_dir = qc_base_dir / "rejected"
    review_dir = qc_base_dir / "review"

    accepted_dir.mkdir(parents=True, exist_ok=True)
    rejected_dir.mkdir(parents=True, exist_ok=True)
    review_dir.mkdir(parents=True, exist_ok=True)

    images = sorted(list(input_dir.glob("*.jpg")) + list(input_dir.glob("*.png")))
    if not images:
        print(f"No images found in {input_dir}")
        return

    print(f"Running Quality Control on {len(images)} images...")

    results = {"accepted": 0, "rejected": 0, "review": 0, "details": {}}

    for img_path in images:
        status, metrics = assess_image_quality(img_path)
        results["details"][img_path.name] = {"status": status, "metrics": metrics}

        if status == "KEEP":
            results["accepted"] += 1
            shutil.copy2(img_path, accepted_dir / img_path.name)
        elif status == "REJECT":
            results["rejected"] += 1
            shutil.copy2(img_path, rejected_dir / img_path.name)
        else: # REVIEW
            results["review"] += 1
            shutil.copy2(img_path, review_dir / img_path.name)

    report_path = qc_base_dir / "qc_summary_report.json"
    with open(report_path, "w", encoding="utf-8") as f:
        json.dump(results, f, indent=2)

    print(f"QC Completed: {results['accepted']} Accepted, {results['rejected']} Rejected, {results['review']} Flagged for Review.")
    print(f"Report saved to {report_path}")

def main():
    parser = argparse.ArgumentParser(description="GeoTrack Quality Control Processor")
    parser.add_argument("--input-dir", default="dataset/palm_dataset_v1.0.0/deduplicated/images", help="Input images folder")
    parser.add_argument("--qc-dir", default="dataset/palm_dataset_v1.0.0/qc", help="QC root folder")
    args = parser.parse_args()

    process_qc_directory(args.input_dir, args.qc_dir)

if __name__ == "__main__":
    main()
