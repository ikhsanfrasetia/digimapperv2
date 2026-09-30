# PROJECT OVERVIEW

## Project Name

GeoTrack Prototype

## Project Type

Offline-first GPS tracking mobile application.

## Main Goal

Build a lightweight offline GPS tracking application similar to Avenza Maps with:

* high GPS accuracy
* low battery usage
* minimal overheating
* smooth offline performance
* lightweight architecture
* production-ready code quality

This version is PROTOTYPE ONLY.

---

# PROTOTYPE SCOPE

## REQUIRED FEATURES

### 1. Realtime GPS Tracking

* realtime location update
* high accuracy GPS
* adaptive sampling
* background tracking

### 2. Offline Map

* offline map rendering
* MBTiles support
* local tile cache
* zoom & pan offline

### 3. Track Recording

* start tracking
* pause tracking
* stop tracking
* save locally

### 4. Waypoints

* add marker
* note
* category
* local storage

### 5. Local History

* saved tracks
* route history
* track statistics

### 6. GPX Export

* export recorded track
* local file save

---

# DO NOT BUILD YET

* backend
* cloud sync
* login system
* online API
* realtime collaboration
* push notification
* analytics dashboard
* social features

---

# FINAL TECH STACK

## FRONTEND

### Framework

Flutter (latest stable)

### State Management

Riverpod

### Local Database

SQLite + Drift ORM

### GPS

geolocator

### Background Tracking

flutter_background_service

### Map Engine

flutter_map

### Offline Map

MBTiles

### Dependency Injection

get_it

### Logging

logger

---

# ARCHITECTURE REQUIREMENTS

## Mandatory Architecture

* Clean Architecture
* Feature-first structure
* Repository Pattern
* SOLID principles
* modular codebase

---

# PERFORMANCE TARGETS

## Battery Usage

Maximum:

* 5–8% battery per hour during tracking

## RAM Usage

Target:

* below 250MB average

## CPU Usage

Target:

* below 15% average

## Heat Target

Application MUST NOT make phone hot during long tracking.

## GPS Accuracy

Open area:

* 1–5 meter

Forest area:

* below 15 meter

---

# GPS OPTIMIZATION REQUIREMENTS

## Adaptive GPS Sampling

### If User Is Stationary

Update every:

* 15–30 seconds

### If User Moves Slowly

Update every:

* 5–10 seconds

### If User Moves Fast

Update every:

* 1–3 seconds

---

## Distance Filter

Ignore update if movement is less than:

* 5 meters

---

## GPS Accuracy Validation

Ignore point if:

```txt
accuracy > 30m
```

---

## GPS Warmup

Before tracking starts:

* wait 5–10 seconds
* collect multiple points
* use most stable coordinate

---

## Kalman Filter

Implement Kalman filtering to reduce GPS noise.

---

# BATTERY OPTIMIZATION RULES

## REQUIRED

* stream-based GPS
* adaptive interval
* lazy rendering
* local caching
* foreground service
* stop unused listeners
* optimized rebuild
* const widgets
* isolate for heavy tasks

---

## FORBIDDEN

* aggressive polling
* infinite loops
* unnecessary rebuilds
* heavy animations
* full-screen repaint
* memory-heavy packages
* updating GPS every second continuously

---

# MAP OPTIMIZATION RULES

## REQUIRED

* vector tile rendering
* local tile cache
* render only visible markers
* efficient redraw
* lazy loading
* repaint boundary

---

## FORBIDDEN

* full map rerender
* excessive marker rebuild
* unnecessary animations

---

# LOCAL DATABASE STRUCTURE

## tracks

```txt
id
name
start_time
end_time
distance
duration
created_at
```

---

## track_points

```txt
id
track_id
latitude
longitude
accuracy
speed
altitude
timestamp
```

---

## waypoints

```txt
id
latitude
longitude
title
description
category
created_at
```

---

# PROJECT FOLDER STRUCTURE

```txt
/lib
  /core
    /constants
    /theme
    /storage
    /utils
    /services

  /features
    /map
    /tracking
    /waypoints
    /history

  /shared
    /widgets

  main.dart
```

---

# FEATURE MODULE STRUCTURE

Example:

```txt
/features/tracking
  /data
    /datasources
    /models
    /repositories

  /domain
    /entities
    /repositories
    /usecases

  /presentation
    /controllers
    /screens
    /widgets
```

---

# DEVELOPMENT PHASES

# PHASE 1 — PROJECT INITIALIZATION

## TASKS

* initialize Flutter app
* install dependencies
* setup Riverpod
* setup Clean Architecture
* setup routing
* setup logger
* setup DI
* setup themes

---

# PHASE 2 — LOCAL DATABASE

## TASKS

* setup Drift ORM
* create SQLite database
* create migration system
* create repositories
* create DAOs

---

# PHASE 3 — GPS ENGINE

## TASKS

* permission handling
* realtime GPS stream
* adaptive GPS sampling
* Kalman filter
* accuracy validator
* background tracking

---

# PHASE 4 — MAP ENGINE

## TASKS

* flutter_map integration
* realtime location marker
* camera follow mode
* offline MBTiles loader
* tile cache manager
* rendering optimization

---

# PHASE 5 — TRACKING SYSTEM

## TASKS

* start tracking
* pause tracking
* resume tracking
* stop tracking
* save local track
* calculate distance
* speed calculation

---

# PHASE 6 — WAYPOINT SYSTEM

## TASKS

* create waypoint
* edit waypoint
* delete waypoint
* save local waypoint

---

# PHASE 7 — HISTORY SYSTEM

## TASKS

* list track history
* track detail screen
* statistics screen

---

# PHASE 8 — GPX EXPORT

## TASKS

* GPX exporter
* KML exporter
* local file saver

---

# MASTER AI AGENT SYSTEM PROMPT

```txt
You are a senior mobile GIS engineer and system architect.

Build a production-ready offline-first GPS tracking application similar to Avenza Maps.

Main goals:
- high GPS accuracy
- low battery usage
- minimal overheating
- smooth offline performance
- lightweight architecture
- scalable codebase
- clean architecture

This is PROTOTYPE ONLY.

Do NOT create:
- backend
- cloud sync
- login system
- realtime collaboration
- analytics

Mandatory stack:

Frontend:
- Flutter
- Riverpod
- Drift ORM
- SQLite
- flutter_map
- geolocator
- flutter_background_service
- get_it

Architecture:
- Clean Architecture
- Feature-first structure
- Repository Pattern
- SOLID principles

Requirements:
- no pseudocode
- generate complete files
- include imports
- null-safe code
- scalable architecture
- production-ready code
- optimized performance
- battery efficient
- memory efficient

GPS requirements:
- adaptive GPS sampling
- Kalman filter
- distance filter
- background tracking
- foreground service
- accuracy validation

Map requirements:
- offline map support
- MBTiles
- local cache
- lazy rendering
- optimized redraw

Whenever generating code:
- explain folder placement
- explain dependencies
- explain setup steps
- generate complete source code
- separate by files
- include best practices

Never generate simplified demo architecture.
Always generate production-quality architecture.
```

---

# TASK PROMPTS FOR GRAVITY AI

# PROMPT 1 — PROJECT INITIALIZATION

```txt
Initialize a production-ready Flutter offline GPS tracking application.

Requirements:
- Clean Architecture
- Riverpod
- Drift ORM
- feature-first structure
- scalable architecture
- production-ready

Generate:
- folder structure
- pubspec.yaml
- dependency injection
- app initialization
- routing
- theme system
- logger setup
- environment config

Generate complete source code.
No pseudocode.
```

---

# PROMPT 2 — SQLITE + DRIFT

```txt
Build a production-ready local database using Drift ORM and SQLite.

Generate:
- database setup
- migrations
- DAOs
- repositories
- entities
- database service

Create tables:
- tracks
- track_points
- waypoints

Generate complete source code.
```

---

# PROMPT 3 — GPS ENGINE

```txt
Build a production-grade realtime GPS engine using geolocator and Riverpod.

Requirements:
- stream architecture
- adaptive GPS sampling
- low battery usage
- high accuracy validation
- distance filter
- Kalman filter
- foreground service
- background tracking

Generate:
- GPS service
- tracking controller
- location entity
- background handler
- accuracy validator
- coordinate processor

Generate complete source code.
No pseudocode.
```

---

# PROMPT 4 — OFFLINE MAP ENGINE

```txt
Build an offline map engine using flutter_map.

Requirements:
- MBTiles support
- local tile cache
- smooth rendering
- low memory usage
- lazy loading
- optimized redraw

Generate:
- map screen
- map controller
- offline tile service
- cache manager
- realtime marker rendering

Generate complete source code.
```

---

# PROMPT 5 — TRACKING SYSTEM

```txt
Build a full GPS tracking system.

Requirements:
- start tracking
- pause tracking
- resume tracking
- stop tracking
- save track locally
- calculate distance
- calculate speed
- realtime updates

Generate:
- tracking service
- tracking repository
- tracking controller
- track entity
- statistics engine

Generate complete source code.
```

---

# PROMPT 6 — WAYPOINT SYSTEM

```txt
Build a waypoint management system.

Requirements:
- create waypoint
- edit waypoint
- delete waypoint
- local storage
- category support

Generate:
- waypoint entity
- waypoint repository
- waypoint service
- waypoint UI

Generate complete source code.
```

---

# PROMPT 7 — GPX EXPORT

```txt
Build a GPX and KML export system.

Requirements:
- export tracks
- generate GPX file
- generate KML file
- save locally

Generate:
- GPX exporter
- KML exporter
- file saver
- export service

Generate complete source code.
```

---

# FINAL NOTES

## DEVELOPMENT PRIORITY

Priority order:

1. GPS stability
2. Offline map stability
3. Battery optimization
4. GPS accuracy
5. UI polish

---

## IMPORTANT

Prototype success depends more on:

* GPS stability
* battery efficiency
* offline reliability

than visual design.

Always optimize performance first.
