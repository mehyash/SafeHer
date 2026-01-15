# Cloud Function Deployment Guide

This guide will walk you through deploying the `synthesizeUserTts` Cloud Function to Firebase.

## Prerequisites

1. **Firebase CLI installed**
   ```bash
   npm install -g firebase-tools
   ```

2. **Firebase login**
   ```bash
   firebase login
   ```

3. **Verify project**
   ```bash
   firebase projects:list
   ```
   Your project ID: `vawmelvh123ocsh7uvfuwvofpvdver`

4. **Enable required APIs** (in Google Cloud Console):
   - Vertex AI API (or Cloud Text-to-Speech API)
   - Cloud Functions API
   - Cloud Storage API
   - Firestore API
   - Eventarc API
   - Cloud Pub/Sub API

## Step-by-Step Deployment

### 1. Navigate to Functions Directory
```bash
cd functions
```

### 2. Install Dependencies (if not already installed)
```bash
npm install
```

### 3. Build TypeScript Code
```bash
npm run build
```
This compiles TypeScript to JavaScript in the `lib/` directory.

### 4. Test Locally (Optional)
```bash
# Run Firebase emulators locally
npm run serve
```
Or in the project root:
```bash
firebase emulators:start --only functions
```

### 5. Lint Code (Automatically runs before deploy)
```bash
npm run lint
```

### 6. Deploy the Function

#### Option A: Deploy all functions
From the project root:
```bash
firebase deploy --only functions
```

#### Option B: Deploy specific function
```bash
firebase deploy --only functions:synthesizeUserTts
```

#### Option C: Deploy with specific project (if not default)
```bash
firebase deploy --only functions --project vawmelvh123ocsh7uvfuwvofpvdver
```

### 7. Monitor Deployment
The deployment process will:
1. Run linting
2. Compile TypeScript
3. Upload the function
4. Show deployment status

Watch for:
- ✅ Function deployed successfully
- ⚠️ Any warnings or errors

### 8. View Function Logs
```bash
# Real-time logs
firebase functions:log

# Logs for specific function
firebase functions:log --only synthesizeUserTts
```

## Post-Deployment Checklist

### ✅ Verify Function Status
```bash
firebase functions:list
```

### ✅ Test the Function
1. Go to Firebase Console → Functions
2. Find `synthesizeUserTts`
3. Check it's active and shows region: `us-central1`

### ✅ Configure Permissions (if needed)
The Cloud Function service account needs:
- Storage Admin (to save audio files)
- Firestore User (to read/write user documents)
- Cloud Functions Invoker (to be callable)

These are usually set automatically, but verify in:
Google Cloud Console → IAM & Admin → Service Accounts

### ✅ Update Firestore Rules (if needed)
Ensure your Firestore rules allow the function to write to user documents:
```javascript
match /users/{userId} {
  // Allow authenticated users and functions to write
  allow write: if request.auth != null || request.auth.token.admin == true;
}
```

## Troubleshooting

### Common Issues

**1. Build Errors**
```bash
# Clean and rebuild
cd functions
rm -rf lib node_modules
npm install
npm run build
```

**2. Permission Errors**
- Check service account permissions in GCP Console
- Ensure APIs are enabled

**3. Deployment Timeout**
- Increase timeout in function config if needed (currently 120s)
- Check network connection

**4. Function Not Invocable**
- Ensure `enforceAppCheck: false` (or configure App Check)
- Check CORS settings if calling from web

**5. TypeScript Compilation Errors**
- Run `npm run build` locally first
- Check `tsconfig.json` settings
- Ensure all types are properly imported

**6. Service Identity Errors**
If you see "Error generating the service identity for eventarc.googleapis.com":
```bash
gcloud services enable eventarc.googleapis.com
gcloud beta services identity create --service=eventarc.googleapis.com
```

### View Detailed Error Logs
```bash
firebase functions:log --only synthesizeUserTts --limit 50
```

## Environment Variables (if needed)
If you need to set environment variables:
```bash
firebase functions:config:set someservice.key="THE API KEY"
firebase deploy --only functions
```

## Rollback (if needed)
```bash
# List previous deployments
firebase functions:list

# View function versions
gcloud functions list --gen2 --region=us-central1

# Rollback to previous version
firebase functions:delete synthesizeUserTts
# Then redeploy previous version
```

## Continuous Deployment

For automatic deployments, you can integrate with CI/CD:

### GitHub Actions Example
```yaml
name: Deploy Functions
on:
  push:
    branches: [main]
    paths:
      - 'functions/**'
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v2
      - uses: actions/setup-node@v2
      - run: cd functions && npm install && npm run build
      - uses: FirebaseExtended/action-hosting-deploy@v0
        with:
          repoToken: '${{ secrets.GITHUB_TOKEN }}'
          firebaseServiceAccount: '${{ secrets.FIREBASE_SERVICE_ACCOUNT }}'
          projectId: vawmelvh123ocsh7uvfuwvofpvdver
```

## Quick Deploy Command
For quick deployment from project root:
```bash
cd functions && npm install && npm run build && cd .. && firebase deploy --only functions
```
