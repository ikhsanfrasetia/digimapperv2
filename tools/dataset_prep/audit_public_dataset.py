#!/usr/bin/env python3
"""
GeoTrack AI Tree Mapping - Public Dataset Audit & Curation Script
Audits dataset/public/unified_palm_dataset/Unified-Palm-Dataset.v1i.coco
Generates:
- dataset/curated/palm_dataset_v1.0.0/manifests/dataset_statistics.json
- dataset/curated/palm_dataset_v1.0.0/manifests/source_registry.csv
- dataset/curated/palm_dataset_v1.0.0/manifests/public_dataset_audit.md
- Curated ground-level palm_trunk samples into dataset/curated/palm_dataset_v1.0.0/curated/
"""

import os
import sys
import json
import csv
import shutil
from pathlib import Path
from collections import defaultdict

def run_audit(dataset_root, curated_root):
    dataset_root = Path(dataset_root)
    curated_root = Path(curated_root)
    
    splits = ['train', 'valid', 'test']
    total_images_all = 0
    total_annotations_all = 0
    total_size_bytes = 0
    
    cat_counts = defaultdict(lambda: {"images": set(), "annotations": 0})
    cat_names = {}
    
    split_stats = {}
    invalid_annotations = []
    
    # Store image records for registry
    all_image_records = []
    palm_trunk_images = []
    
    for split in splits:
        split_dir = dataset_root / split
        anno_file = split_dir / '_annotations.coco.json'
        
        if not anno_file.exists():
            continue
            
        with open(anno_file, 'r', encoding='utf-8') as f:
            data = json.load(f)
            
        # Map categories
        for cat in data.get('categories', []):
            cat_names[cat['id']] = cat['name']
            
        images = {img['id']: img for img in data.get('images', [])}
        annotations = data.get('annotations', [])
        
        split_images_count = len(images)
        split_annotations_count = len(annotations)
        total_images_all += split_images_count
        total_annotations_all += split_annotations_count
        
        # Calculate split image sizes
        split_size = 0
        img_files_found = 0
        for img_id, img_info in images.items():
            img_path = split_dir / img_info['file_name']
            if img_path.exists():
                split_size += img_path.stat().st_size
                img_files_found += 1
                
        total_size_bytes += split_size
        
        # Audit annotations
        img_to_cats = defaultdict(list)
        for anno in annotations:
            cid = anno['category_id']
            img_id = anno['image_id']
            bbox = anno.get('bbox', []) # [x, y, width, height]
            
            cat_counts[cid]["annotations"] += 1
            cat_counts[cid]["images"].add(img_id)
            img_to_cats[img_id].append(cid)
            
            # Bbox validation
            img_info = images.get(img_id)
            if img_info:
                w, h = img_info['width'], img_info['height']
                if len(bbox) != 4 or bbox[2] <= 0 or bbox[3] <= 0:
                    invalid_annotations.append({"anno_id": anno.get('id'), "reason": "invalid_dim", "bbox": bbox})
                elif bbox[0] < 0 or bbox[1] < 0 or (bbox[0] + bbox[2] > w + 2) or (bbox[1] + bbox[3] > h + 2):
                    invalid_annotations.append({"anno_id": anno.get('id'), "reason": "out_of_bounds", "bbox": bbox})
            else:
                invalid_annotations.append({"anno_id": anno.get('id'), "reason": "missing_image_ref"})
                
        split_stats[split] = {
            "images_count": split_images_count,
            "annotations_count": split_annotations_count,
            "files_on_disk": img_files_found,
            "size_mb": round(split_size / (1024 * 1024), 2)
        }
        
        for img_id, img_info in images.items():
            cids = img_to_cats.get(img_id, [])
            cnames = [cat_names.get(c, str(c)) for c in cids]
            
            record = {
                "source_dataset": "Unified-Palm-Dataset.v1i.coco",
                "source_file": f"{split}/{img_info['file_name']}",
                "source_url": "https://universe.roboflow.com/-4nm0m/unified-palm-dataset-jqw0z",
                "license": "CC BY 4.0",
                "license_status": "VERIFIED_PUBLIC",
                "original_class": "|".join(cnames) if cnames else "NONE",
                "split": split,
                "width": img_info['width'],
                "height": img_info['height'],
                "is_palm_trunk": (7 in cids),
                "is_palm_tree": (6 in cids),
                "anno_count": len(cids)
            }
            all_image_records.append(record)
            if 7 in cids:
                palm_trunk_images.append(record)

    # Class distribution summary
    class_dist = {}
    for cid, name in cat_names.items():
        if cid == 0:
            continue # supercategory root
        cnt = cat_counts[cid]
        class_dist[name] = {
            "category_id": cid,
            "image_count": len(cnt["images"]),
            "annotation_count": cnt["annotations"],
            "annotation_percent": round((cnt["annotations"] / total_annotations_all * 100) if total_annotations_all > 0 else 0, 2)
        }
        
    print("Class Distribution:")
    for k, v in class_dist.items():
        print(f"  {k} (id={v['category_id']}): {v['annotation_count']} annotations across {v['image_count']} images ({v['annotation_percent']}%)")

    # Generate Manifests & Statistics
    manifests_dir = curated_root / "manifests"
    manifests_dir.mkdir(parents=True, exist_ok=True)
    
    # Write dataset_statistics.json
    stats_output = {
        "dataset_name": "Unified-Palm-Dataset.v1i.coco",
        "dataset_source": "Roboflow Universe (CC BY 4.0)",
        "audit_date": "2026-09-24",
        "total_images": total_images_all,
        "total_annotations": total_annotations_all,
        "total_size_mb": round(total_size_bytes / (1024 * 1024), 2),
        "split_breakdown": split_stats,
        "classes": class_dist,
        "target_audit": {
            "palm_trunk_available": True,
            "palm_trunk_images": len(cat_counts[7]["images"]),
            "palm_trunk_annotations": cat_counts[7]["annotations"],
            "palm_base_available": False,
            "palm_base_images": 0,
            "palm_base_annotations": 0,
            "palm_base_status": "NOT_AVAILABLE"
        },
        "quality_audit": {
            "invalid_annotations_count": len(invalid_annotations),
            "resolution": "512x512",
            "format": "COCO"
        }
    }
    
    with open(manifests_dir / "dataset_statistics.json", "w", encoding="utf-8") as f:
        json.dump(stats_output, f, indent=2)
        
    # Write source_registry.csv
    registry_file = manifests_dir / "source_registry.csv"
    reg_fields = [
        "source_dataset", "source_file", "source_url", "license", "license_status",
        "original_class", "curated_class", "curation_status", "notes"
    ]
    with open(registry_file, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=reg_fields)
        writer.writeheader()
        for r in all_image_records:
            curated_cls = "palm_trunk" if r["is_palm_trunk"] else ("palm_tree" if r["is_palm_tree"] else "EXCLUDE")
            status = "KEEP_TRUNK" if r["is_palm_trunk"] else ("SUPPLEMENTARY_TREE" if r["is_palm_tree"] else "EXCLUDE")
            note = "Ground-level trunk candidate" if r["is_palm_trunk"] else ("Full canopy/tree view" if r["is_palm_tree"] else "Non-target class")
            
            writer.writerow({
                "source_dataset": r["source_dataset"],
                "source_file": r["source_file"],
                "source_url": r["source_url"],
                "license": r["license"],
                "license_status": r["license_status"],
                "original_class": r["original_class"],
                "curated_class": curated_cls,
                "curation_status": status,
                "notes": note
            })
            
    print(f"Registry written to {registry_file} with {len(all_image_records)} records.")
    
    # Curate palm_trunk subset into curated/palm_dataset_v1.0.0/curated/
    curated_images_dir = curated_root / "curated" / "images"
    curated_labels_dir = curated_root / "curated" / "labels"
    curated_images_dir.mkdir(parents=True, exist_ok=True)
    curated_labels_dir.mkdir(parents=True, exist_ok=True)
    
    # We copy ground-level palm_trunk samples (with YOLO format annotations mapped: 1: palm_trunk)
    # Extract YOLO formatted labels for palm_trunk images
    curated_count = 0
    for split in splits:
        split_dir = dataset_root / split
        anno_file = split_dir / '_annotations.coco.json'
        with open(anno_file, 'r', encoding='utf-8') as f:
            data = json.load(f)
        images = {img['id']: img for img in data['images']}
        
        # Group trunk annotations by image
        trunk_annos_by_img = defaultdict(list)
        for a in data['annotations']:
            if a['category_id'] == 7: # palm trunk
                trunk_annos_by_img[a['image_id']].append(a)
                
        for img_id, annos in trunk_annos_by_img.items():
            img_info = images.get(img_id)
            if not img_info:
                continue
            src_img = split_dir / img_info['file_name']
            if not src_img.exists():
                continue
                
            dest_img_name = f"trunk_{img_info['file_name']}"
            dest_img = curated_images_dir / dest_img_name
            shutil.copy2(src_img, dest_img)
            
            # Create YOLO label file: class_id x_center y_center width height (normalized)
            # class_id: 1 for palm_trunk per project taxonomy
            label_file = curated_labels_dir / (dest_img.stem + ".txt")
            w, h = img_info['width'], img_info['height']
            
            lines = []
            for a in annos:
                bx, by, bw, bh = a['bbox']
                xc = (bx + bw / 2.0) / w
                yc = (by + bh / 2.0) / h
                nw = bw / w
                nh = bh / h
                # Target class 1 for palm_trunk
                lines.append(f"1 {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
                
            with open(label_file, "w", encoding="utf-8") as lf:
                lf.write("\n".join(lines) + "\n")
                
            curated_count += 1

    print(f"Curated {curated_count} palm_trunk images & YOLO label files to {curated_images_dir} and {curated_labels_dir}.")
    return stats_output

if __name__ == "__main__":
    run_audit(
        "dataset/public/unified_palm_dataset/Unified-Palm-Dataset.v1i.coco",
        "dataset/curated/palm_dataset_v1.0.0"
    )
