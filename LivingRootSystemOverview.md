# Living Root System Overview

## What Living Root Is

Living Root is a mobile-first monitoring product that translates environmental telemetry into a calm, readable experience. The app is designed so users can understand system health in seconds, then drill down only when needed.

Primary user outcomes:

- Fast health read: `Stable`, `Warning`, or `Critical`.
- Clear metric visibility for pH, EC, water temperature, and water level.
- Trend exploration through chart ranges (`24h`, `7d`, `30d`).
- Actionable interpretation through insights and alerts.
- Reliable behavior with offline fallback and cached data.

## Product Experience Principles

- Mobile-first by default: key information above the fold.
- Minimal cognitive load: simple state language and clean hierarchy.
- Progressive disclosure: deeper detail is available without cluttering the first view.
- Native platform feel: responsive pull-to-refresh, badges, and predictable navigation.

## Current Client Architecture

The iOS client is implemented with:

- SwiftUI + Observation (`@Observable`, `@Bindable`).
- Layered structure: `App`, `DesignSystem`, `Models`, `Services`, `Features`.
- Repository-driven data orchestration (`MonitoringRepository`).
- Local persistence for fallback (`SwiftData`, `CachedSnapshotRecord`).

Core modules:

- `App/`: dependency wiring and root tab composition.
- `Features/`: `Dashboard`, `Insights`, `Alerts`, `Settings`.
- `Models/Domain/`: snapshot and domain types.
- `Services/`: data source, cache, user preferences, debug toggles.
- `DesignSystem/`: shared tokens and reusable UI components.

## How the System Works End-to-End

1. App starts and boots dependencies.
2. Repository loads snapshot data (initial load or manual refresh).
3. Primary path: fetch fresh snapshot from API service.
4. Success path: snapshot updates UI and is persisted locally.
5. Failure path: repository falls back to cached snapshot and exposes status messaging.
6. Features render the same shared snapshot in different views:
   - Dashboard: health state + metric cards + trends.
   - Insights: interpreted observations sorted by recency.
   - Alerts: time-ordered alerts with unread management.
   - Settings: units, refresh action, and debug-only toggles.

## Domain Model at a Glance

- `MonitoringSnapshot`
  - `generatedAt`
  - `systemState` (`stable`, `warning`, `critical`)
  - `metrics: [MetricReading]`
  - `insights: [InsightItem]`
  - `alerts: [AlertItem]`
- `MetricReading`
  - `kind` (`ph`, `ec`, `waterTemperature`, `waterLevel`)
  - `value`
  - `historyByRange` (`day24`, `day7`, `day30`) -> `[MetricSample]`
- `AlertItem`
  - includes `isUnread` and `relatedState`
- `InsightItem`
  - includes timestamp and related state

## Why This Matters for Vapor Backend Work

The backend should preserve the client's "single coherent snapshot" model and mobile-first performance profile. The fastest path to value is to deliver data that can directly populate the existing domain structures with minimal client-side translation.
