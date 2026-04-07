# 🛡️ Bitdefender GravityZone Automation Setup

This project automates the **installation, validation, and policy management** of Bitdefender GravityZone Endpoint Security on a Windows machine using PowerShell.

---

## 📁 Project Structure

```
Bitdefender-Gravityzone/
│
├── installer/
│   └── epskit_x64_8.26.4.628/
│       ├── epskit_x64.exe
│       ├── installer.xml
│
├── scripts/
│   └── install_bitdefender.ps1
│
├── logs/
│   ├── bd_log.txt
│   └── bd_report.txt
│
├── docs/
│   └── README.md
│
└── config/
    └── config.ps1
```

---

## ⚙️ Features

* Silent installation of Bitdefender GravityZone agent
* Automatic UI handling (Finish button click)
* Service validation
* Windows Security Center (WSC) verification
* Registry-based Real-Time Protection (RTP) validation
* API-based policy assignment (RTP ON / OFF)
* Microsoft Defender status verification
* Logging and reporting

---

## 🚀 Prerequisites

### 1. Administrator Privileges

You **must run PowerShell as Administrator**.

---

### 2. Bitdefender Installation Kit

Download the **Full Installation Kit (NOT downloader)** from GravityZone.

Ensure the following structure:

```
installer/
└── epskit_x64_8.26.4.628/
    ├── epskit_x64.exe
    ├── installer.xml
    └── other files
```

⚠️ **Do NOT:**

* Rename `epskit_x64.exe`
* Move the `.exe` without `installer.xml`
* Use only the `.exe` file

---

### 3. API Access

Make sure you have:

* API Key from GravityZone
* Enabled APIs: Network, Policies

---

## ▶️ How to Run

### Step 1: Open PowerShell as Administrator

---

### Step 2: Navigate to Scripts Folder

```powershell
cd scripts
```

---

### Step 3: Run the Script

```powershell
powershell.exe -ExecutionPolicy Bypass -File .\install_bitdefender.ps1 -installerPath "..\installer\epskit_x64_8.26.4.628\epskit_x64.exe"
```

---

## 🔄 Execution Flow

```
Installation
   ↓
Service Validation
   ↓
WSC Verification
   ↓
RTP Registry Check
   ↓
Fetch Endpoint ID (API)
   ↓
Assign RTP ON Policy
   ↓
Verify Defender OFF
   ↓
Assign RTP OFF Policy
   ↓
Verify Defender ON
```

---

## 📄 Logs & Reports

### 📌 Log File

```
logs/bd_log.txt
```

Contains:

* Installation progress
* Service checks
* API operations
* Errors

---

### 📌 Report File

```
logs/bd_report.txt
```

Contains:

* PASS/FAIL results for:

  * Defender OFF
  * Defender ON

---

## 🔐 API Configuration

Inside the script:

```powershell
$API_KEY = "YOUR_API_KEY"
$BaseURL = "https://cloud.gravityzone.bitdefender.com/api/v1.0/jsonrpc/"
```

### Policies Used

```powershell
$Policy_RTP_ON  = "<Policy ID>"
$Policy_RTP_OFF = "<Policy ID>"
```

---

## 🧪 Validation Checks

| Check          | Description                              |
| -------------- | ---------------------------------------- |
| Service Check  | Ensures Bitdefender services are running |
| WSC Check      | Confirms AV is registered                |
| Registry Check | Confirms RTP is active                   |
| Defender Check | Validates RTP behavior via Defender      |

---

## ❗ Common Issues & Fixes

### 🔴 Installation Failed (installer.xml error)

**Cause:**

* Missing `installer.xml`
* Using only `.exe`

**Fix:**

* Use full epskit folder

---

### 🔴 Requires Elevation Error

**Fix:**
Run PowerShell as Administrator

---

### 🔴 API 404 Error

**Fix:**

* Use correct URL:

```
https://cloud.gravityzone.bitdefender.com/api/v1.0/jsonrpc/network

```

### 🔴 Endpoint Not Found

**Fix:**

* Ensure agent is installed and synced
* Wait 1–2 minutes after installation


## ✅ Conclusion

This script provides a **complete automated workflow** for:

✔ Installing Bitdefender
✔ Verifying security status
✔ Managing RTP via policies
✔ Validating Defender behavior

