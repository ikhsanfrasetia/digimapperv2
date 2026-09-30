#!/usr/bin/env python3
"""
GeoTrack AI Tree Mapping - Field Video Frame Extractor
Extracts keyframes from plantation survey MP4/MOV videos at a configurable rate (2-3 FPS)
and saves corresponding frame extraction metadata.
"""

import os
import sys
import json
import argparse
import hashlib
from pathlib import Path

def extract_frames_from_video(video_path, output_dir, metadata_dir, extraction_fps=2.5):
    """
    Extracts keyframes from video_path into output_dir.
    Uses OpenCV if available, or gracefully reports required dependencies.
    """
    try:
        import cv2
    except ImportError:
        print("ERROR: OpenCV (cv2) is required for video extraction. Run: pip install opencv-python")
        return 0

    video_path = Path(video_path)
    output_dir = Path(output_dir)
    metadata_dir = Path(metadata_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    metadata_dir.mkdir(parents=True, exist_ok=True)

    cap = cv2.VideoCapture(str(video_path))
    if not cap.isOpened():
        print(f"ERROR: Cannot open video file {video_path}")
        return 0

    native_fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    total_native_frames = int(cap.get(cv2.CAP_PROP_FRAME_COUNT))
    duration_sec = total_native_frames / native_fps if native_fps > 0 else 0
    frame_interval = max(1, int(round(native_fps / extraction_fps)))

    base_name = video_path.stem
    extracted_records = []
    frame_idx = 0
    saved_count = 0

    print(f"Processing: {video_path.name} ({duration_sec:.1f}s @ {native_fps:.1f} FPS, interval={frame_interval})")

    while True:
        ret, frame = cap.read()
        if not ret:
            break

        if frame_idx % frame_interval == 0:
            timestamp_sec = frame_idx / native_fps
            frame_filename = f"{base_name}_F{saved_count:06d}.jpg"
            frame_path = output_dir / frame_filename

            # Save JPEG with standard quality
            cv2.imwrite(str(frame_path), frame, [int(cv2.IMWRITE_JPEG_QUALITY), 95])

            # Calculate SHA256
            with open(frame_path, "rb") as f:
                sha256 = hashlib.sha256(f.read()).hexdigest()

            h, w = frame.shape[:2]
            record = {
                "frame_filename": frame_filename,
                "source_video": video_path.name,
                "timestamp_sec": round(timestamp_sec, 3),
                "frame_number": frame_idx,
                "saved_index": saved_count,
                "resolution": f"{w}x{h}",
                "sha256": sha256
            }
            extracted_records.append(record)
            saved_count += 1

        frame_idx += 1

    cap.release()

    meta_file = metadata_dir / f"{base_name}_extraction_meta.json"
    with open(meta_file, "w", encoding="utf-8") as f:
        json.dump({
            "source_video": video_path.name,
            "extraction_fps": extraction_fps,
            "native_fps": native_fps,
            "total_extracted": saved_count,
            "frames": extracted_records
        }, f, indent=2)

    print(f"Extracted {saved_count} frames to {output_dir}")
    return saved_count

def main():
    parser = argparse.ArgumentParser(description="GeoTrack Video Frame Extractor")
    parser.add_argument("--video-dir", default="dataset/palm_dataset_v1.0.0/raw/videos", help="Path to raw videos")
    parser.add_argument("--output-dir", default="dataset/palm_dataset_v1.0.0/extracted/images", help="Output directory")
    parser.add_argument("--metadata-dir", default="dataset/palm_dataset_v1.0.0/extracted/metadata", help="Metadata directory")
    parser.add_argument("--fps", type=float, default=2.5, help="Extraction frame rate (default: 2.5 FPS)")
    args = parser.parse_args()

    v_dir = Path(args.video_dir)
    if not v_dir.exists():
        print(f"Video directory does not exist: {v_dir}")
        return

    video_files = list(v_dir.glob("*.mp4")) + list(v_dir.glob("*.mov"))
    if not video_files:
        print(f"No video files found in {v_dir}. (Ready for field collection recordings).")
        return

    total = 0
    for vf in video_files:
        total += extract_frames_from_video(vf, args.output_dir, args.metadata_dir, args.fps)
    print(f"Total extracted across all videos: {total}")

if __name__ == "__main__":
    main()
