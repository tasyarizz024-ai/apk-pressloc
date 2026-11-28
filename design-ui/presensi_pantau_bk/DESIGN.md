---
name: Presensi & Pantau BK
colors:
  surface: '#fcf9f8'
  surface-dim: '#dcd9d9'
  surface-bright: '#fcf9f8'
  surface-container-lowest: '#ffffff'
  surface-container-low: '#f6f3f2'
  surface-container: '#f0eded'
  surface-container-high: '#eae7e7'
  surface-container-highest: '#e4e2e1'
  on-surface: '#1b1c1c'
  on-surface-variant: '#564242'
  inverse-surface: '#303030'
  inverse-on-surface: '#f3f0f0'
  outline: '#897172'
  outline-variant: '#dcc0c0'
  surface-tint: '#a13c46'
  primary: '#5b0617'
  on-primary: '#ffffff'
  primary-container: '#7a1f2b'
  on-primary-container: '#ff8b92'
  inverse-primary: '#ffb3b5'
  secondary: '#99434c'
  on-secondary: '#ffffff'
  secondary-container: '#ff959e'
  on-secondary-container: '#792a34'
  tertiary: '#2f292a'
  on-tertiary: '#ffffff'
  tertiary-container: '#463f40'
  on-tertiary-container: '#b5aaab'
  error: '#ba1a1a'
  on-error: '#ffffff'
  error-container: '#ffdad6'
  on-error-container: '#93000a'
  primary-fixed: '#ffdada'
  primary-fixed-dim: '#ffb3b5'
  on-primary-fixed: '#40000c'
  on-primary-fixed-variant: '#822530'
  secondary-fixed: '#ffdadb'
  secondary-fixed-dim: '#ffb2b7'
  on-secondary-fixed: '#40000e'
  on-secondary-fixed-variant: '#7b2c36'
  tertiary-fixed: '#ebe0e1'
  tertiary-fixed-dim: '#cfc4c5'
  on-tertiary-fixed: '#201a1b'
  on-tertiary-fixed-variant: '#4c4546'
  background: '#fcf9f8'
  on-background: '#1b1c1c'
  surface-variant: '#e4e2e1'
typography:
  headline-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 22px
    fontWeight: '700'
    lineHeight: 28px
  headline-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 18px
    fontWeight: '700'
    lineHeight: 24px
  headline-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 16px
    fontWeight: '600'
    lineHeight: 22px
  title-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 15px
    fontWeight: '600'
    lineHeight: 20px
  title-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '600'
    lineHeight: 18px
  body-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 14px
    fontWeight: '400'
    lineHeight: 20px
  body-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 13px
    fontWeight: '400'
    lineHeight: 18px
  body-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 12px
    fontWeight: '400'
    lineHeight: 16px
  label-lg:
    fontFamily: Plus Jakarta Sans
    fontSize: 13px
    fontWeight: '600'
    lineHeight: 18px
    letterSpacing: 0.1px
  label-md:
    fontFamily: Plus Jakarta Sans
    fontSize: 11px
    fontWeight: '600'
    lineHeight: 14px
    letterSpacing: 0.3px
  label-sm:
    fontFamily: Plus Jakarta Sans
    fontSize: 10px
    fontWeight: '700'
    lineHeight: 12px
    letterSpacing: 0.5px
rounded:
  sm: 0.25rem
  DEFAULT: 0.5rem
  md: 0.75rem
  lg: 1rem
  xl: 1.5rem
  full: 9999px
spacing:
  gutter: 0.75rem
  margin: 1rem
  space-xs: 0.25rem
  space-sm: 0.5rem
  space-md: 0.75rem
  space-lg: 1rem
  space-xl: 1.5rem
---

## Brand & Style

This design system serves an institutional yet deeply empathetic mobile utility: empowering Indonesian School Guidance Counselors (*Guru BK*) and high school/vocational students with transparent attendance and perimeter-based location monitoring. 

The aesthetic is **Modern Institutional Elegance**. It synthesizes civic authority and contemporary Indonesian academic prestige with approachable, calm dignity. Guidance counselors require clarity, actionable oversight, and emotional calm when handling student attendance alerts; students require an inviting, non-punitive, and transparent interface that makes daily check-ins effortless and reassuring.

Visual characteristics:
- **Atmosphere:** Polished, warm, civic, protective, and respectful.
- **Visual Style:** Soft-layer modernism. It balances pure white operational clarity with warm maroon identity accents, utilizing generous whitespace, soft rounded containers, and gentle tonal tinting rather than sterile enterprise grids.
- **Language & Tone:** Strictly formal yet warm Indonesian (*Bahasa Indonesia baku, komunikatif, dan solutif*). Labels avoid cold surveillance jargon (e.g., using *Status Lokasi Siswa* instead of *Pelacakan Target*, and *Konfirmasi Kehadiran* instead of *Check-in/Check-out*).

## Colors

The palette is rooted in a dignified Indonesian academic maroon, balanced by soft supportive blush surfaces and distinct semantic indicators for rapid scanning by counselors during morning check-in waves.

### Core Swatches
- **Primary Maroon (`#7A1F2B`):** Brand anchor. Used for primary CTA buttons, selected navigation icons, prominent counter numbers, and key interactive focal points.
- **Dark Maroon (`#5C1420`):** Deeper contrast tier. Used for primary top app bars, header banners, modal header bands, and active pressed states.
- **Soft Blush (`#F9EDEE`):** Tonal surface base. Applied to card backgrounds, filter tag backdrops, active list selections, and badge containers. Keeps the layout soft on the eyes during prolonged administrative sessions.
- **Canvas White (`#FFFFFF`):** Base canvas background for cards, popovers, sheets, and bottom navigation bars.
- **Primary Text Dark Gray (`#2B2B2B`):** High-legibility neutral for titles, student names, and primary body copy. Softened from pure black to mitigate eye fatigue on Android OLED screens.
- **Muted Gray (`#666666`):** Secondary neutral for metadata, timestamps, NISN/class labels, and placeholder text.
- **Border/Divider Line (`#EAD5D8`):** Ultra-subtle warm maroon-gray for crisp dividers and inactive field strokes.

### Semantic Status Indicators
- **Aman / Hadir di Sekolah (`#2E7D32`):** Student is inside the verified geofence polygon. Accompanied by `#E8F5E9` background tint.
- **Peringatan / Menuju Sekolah (`#F9A825`):** Device signal pending, transit delay, or unverified radius. Accompanied by `#FFF8E1` background tint.
- **Peringatan Kritis / Di Luar Area (`#D32F2F`):** Student is confirmed outside the school boundaries during active learning hours. Accompanied by `#FFEBEE` background tint.

## Typography

The type system relies on **Plus Jakarta Sans** (a modern geometric sans-serif engineered with exceptional clarity for digital interfaces, rooted in Indonesian typographic heritage). Its clear counters, generous x-height, and precise vertical proportion ensure crisp readability on high-density 360dp mobile viewports.

### Hierarchy Rules
- **Header Displays (`headline-lg` & `headline-md`):** Reserved for top dashboard greetings (*"Selamat Pagi, Ibu Rahma"*), total summary metric figures, and primary map sheet titles. Rendered in dark maroon (`#5C1420`) or primary dark gray (`#2B2B2B`).
- **Section & Card Titles (`headline-sm` & `title-md`):** Used for student card names, daily attendance metrics, and quick filter sheet titles. Always weight 600 or 700.
- **Body & Data (`body-lg` & `body-md`):** Employed for descriptive guidance notes, location timestamps (*"Pembaruan GPS: 07.14 WIB"*), and address metadata.
- **Status & Navigation Labels (`label-md` & `label-sm`):** Rendered in uppercase or title-case for status chips (*"DI DALAM SEKOLAH"*, *"TERLAMBAT"*, *"IZIN"*), micro-tags for class identification (*"XII MIPA 2"*), and bottom bar navigation labels.

## Layout & Spacing

The interface is architected for standard compact Android viewports starting at **360px × 800px**. It adopts a fluid single-column mobile rhythm governed by an 8dp baseline grid (with 4dp sub-steps for micro alignments).

### Viewport Metrics & Margins
- **Screen Margin (`margin`):** `16px` (`1rem`) on left and right borders ensures content avoids device bezel clipping while preserving maximum horizontal layout width on 360dp devices.
- **Internal Card Gutters (`gutter`):** `12px` (`0.75rem`) between split metrics cards (e.g., side-by-side stats: "Hadir: 342" vs "Di Luar Area: 4").
- **Vertical Flow Rhythm:**
  - `space-xs` (4px): Spacing between badge icons and label text.
  - `space-sm` (8px): Spacing between student name and class subtitle; gap between metric counters.
  - `space-md` (12px): Padding inside search inputs, micro list dividers, and chip margins.
  - `space-lg` (16px): Internal padding for summary cards, student list item cells, and bottom sheet action containers.
  - `space-xl` (24px): Separation between distinct screen modules (e.g., Quick Stats Summary block transitioning to Recent Geofence Alerts list).

### Responsive Adaptation
- **Mobile Viewport (360px - 412px):** Single-column stacked cards. Metric summaries use a 2x2 grid. Interactive actions adhere to a minimum touch target height of `48px`.
- **Top App Bar Safe Zone:** Fixed `56px` height below system status bar, providing ample room for back navigation, title, and alert bell actions.
- **Bottom Navigation Safe Zone:** Fixed `64px` height plus device navigation bar inset, keeping primary tab switches accessible to one-handed thumb interaction.

## Elevation & Depth

Visual hierarchy relies on **Tonal Layering** combined with **Ambient Soft Tinted Shadows**. Heavy dropped drop shadows are avoided to maintain an airy, clean academic feel.

### Surface Tiers
1. **Canvas Base (Level 0):** Pure white (`#FFFFFF`) or subtle canvas tint (`#FAFAFA`) representing the root canvas.
2. **Structural Panels & Cards (Level 1):** Soft Blush (`#F9EDEE`) surface or White with a refined dual-property shadow: `box-shadow: 0 2px 8px rgba(122, 31, 43, 0.05), 0 1px 2px rgba(0, 0, 0, 0.04)`. A hairline border of `1px solid #F0DFE1` is applied to prevent optical blending.
3. **Floating Controls & Action Buttons (Level 2):** Primary CTA buttons and floating location target buttons utilize: `box-shadow: 0 4px 12px rgba(122, 31, 43, 0.20)`.
4. **Modal Sheets & Geofence Bottom Trays (Level 3):** Bottom sheets that slide up over the live school perimeter map use: `box-shadow: 0 -4px 20px rgba(43, 43, 43, 0.12)`, anchored by a 16px top corner radius.

This subtle maroon-tinted ambient lighting guarantees that interactive elements feel lifted directly from the academic canvas without jarring contrast.

## Shapes

The design system enforces a consistent **16px base corner radius (`rounded-lg`)** for prominent containers, bringing a safe, approachable, humanistic contour to administrative workflows.

- **Primary Cards & Modals:** Standardized to `16px` border-radius (`rounded-lg`). Cards never present sharp 90-degree corners.
- **Inputs & Action Buttons:** Standardized to `12px` to `16px` border-radius, maintaining consistent curvature across interactive fields.
- **Status Badges & Avatar Containers:** Fully pill-shaped (`9999px`) for chips, or circular (`50%`) for student profile photos and map radar pins.

## Components

### 1. Buttons
- **Primary Action (e.g., *"Konfirmasi Presensi"*, *"Hubungi Siswa"*):** Full-bleed or card-width with a height of `48px`. Background is Primary Maroon (`#7A1F2B`), active state transitions to Dark Maroon (`#5C1420`). Text is White `label-lg`, center-aligned. Corner radius is `16px`. Soft glow shadow on resting state.
- **Secondary Action (e.g., *"Lihat Riwayat Lokasi"*):** Background is Soft Blush (`#F9EDEE`) with Primary Maroon text and a subtle `1px solid #EAD5D8` border. No shadow.
- **Emergency / Alert Action (e.g., *"Panggil Orang Tua"*):** Background is Light Alert Tint (`#FFEBEE`), text is Alert Red (`#D32F2F`), border `1px solid #FFCDD2`.

### 2. Status Chips & Badges
- **Compact Badge:** Height `24px` to `28px`, padding `4px 10px`, border-radius `9999px` (pill).
  - *Hadir / Dalam Radius:* Background `#E8F5E9`, text `#2E7D32`, icon: checkmark SVG (`14px`).
  - *Di Luar Area (Alert):* Background `#FFEBEE`, text `#D32F2F`, icon: warning triangle SVG (`14px`).
  - *Belum Terpantau:* Background `#FFF8E1`, text `#F9A825`, icon: clock/hourglass SVG (`14px`).

### 3. Student List Items
- Container: Surface White with Soft Blush (`#F9EDEE`) border or fill. Padding `12px 16px`, corner radius `16px`.
- Avatar: `44px × 44px` rounded circle with a 1.5px border colored according to status (green/red/amber).
- Layout: Student name (`title-sm`, `#2B2B2B`) on top, NISN and class (`body-sm`, `#666666`) below. Right side displays the Status Chip stacked above the last recorded location timestamp (*"07.02 WIB"*).

### 4. Input Fields (Search & Attendance Notes)
- Height `48px`, background `#FFFFFF`, border `1.5px solid #EAD5D8`, border-radius `12px`.
- Left-aligned search or location pin icon in `#7A1F2B`.
- Placeholder text in `#666666`. Active focus state triggers an outline border of `#7A1F2B` with an ambient glow of `rgba(122, 31, 43, 0.12)`.

### 5. Geofence Map Summary Card (Counselor Overview)
- A specialized card placed atop the live map view. 
- Background: Canvas White with a 16px corner radius and high elevation.
- Structure: Divided into 3 columns:
  - *Hadir di Kelas* (Green indicator, count in `headline-md`)
  - *Izin / Sakit* (Amber indicator, count in `headline-md`)
  - *Di Luar Radius* (Red indicator with pulse animation, count in `headline-md`)

### 6. Checkboxes & Toggle Controls
- Size: `20px × 20px`, corner radius `6px`.
- Unchecked: White surface with `#EAD5D8` border stroke.
- Checked: Solid Primary Maroon (`#7A1F2B`) with crisp white SVG check icon.