# GPG Key Management for YubiKey

This project provides a script to generate hardened GPG keys (RSA 4096) specifically designed for compatibility with YubiKey 4 and later.

## Prerequisites

- `gnupg` (GPG) installed.
- `yubikey-manager` (`ykman`) installed (optional, for factory reset).
- A YubiKey (YubiKey 4 only supports RSA up to 4096-bit).

## 1. Create GPG Keys

The `create_gpg_rsa4096.sh` script generates a master key with Certify (C) capability and three subkeys for Sign (S), Encrypt (E), and Authenticate (A).

### How to run:

```bash
chmod +x create_gpg_rsa4096.sh
./create_gpg_rsa4096.sh
```

The script will:
1. Ask for your name and email.
2. Create a dedicated GPG home directory at `$(pwd)/gpg-<email>`.
3. Apply hardened `gpg.conf` settings (AES256, SHA512, etc.).
4. Generate a 4096-bit RSA master key and three subkeys.
5. Export the keys to the `backups/` folder within the new GPG home.

### Output Files in `backups/`:
- `public.asc`: Your public key.
- `master.asc`: Your master secret key + all subkeys (**KEEP EXTREMELY SAFE/OFFLINE**).
- `subkeys.asc`: Only your secret subkeys (safer for handling when setting up multiple YubiKeys).
- `revoke.asc`: Revocation certificate.

## 2. Prepare Your YubiKey

Before importing keys, you may want to reset the YubiKey's OpenPGP application to a clean state.

### Factory Reset (Optional)
**WARNING:** This deletes all existing OpenPGP keys and resets PINs to defaults.
```bash
ykman openpgp reset
```

### Change PINs (Recommended)
Default PIN is `123456`. Default Admin PIN is `12345678`.

1. Run `gpg --card-edit`.
2. Type `admin` to enable administrative commands.
3. Type `passwd` to open the PIN management menu.
4. Select `1` to change the User PIN.
5. Select `3` to change the Admin PIN.
6. Select `4` to set a Reset Code (useful if you forget your User PIN).
7. Type `q` twice to exit.

## 3. Import to YubiKey

Moving keys to a YubiKey is a **destructive** operation for the local GNUPGHOME. The keys are "moved" (deleted locally and stored on the hardware). **Ensure you have verified your backups in the `backups/` folder before proceeding.**

### Option A: Immediate Import (Right after creation)
```bash
export GNUPGHOME=$(pwd)/gpg-<your_sanitized_email>
# Proceed to "Hardware Transfer Steps"
```

### Option B: Recovery/New Machine Import (From backups)
```bash
export GNUPGHOME=$(mktemp -d)
chmod 700 "$GNUPGHOME"
gpg --import backups/public.asc
gpg --import backups/subkeys.asc
# Proceed to "Hardware Transfer Steps"
```

---

### Hardware Transfer Steps

1. **Open the key for editing:**
   ```bash
   gpg --edit-key <your_email>
   ```

2. **Inside the GPG prompt:**
   - Type `toggle` to switch to secret key mode (you should see `ssb` instead of `sub`).
   
   - **Signature Key:** 
     - Type `key 1` (A `*` will appear next to the first subkey).
     - Type `keytocard`.
     - Select `1` (Signature).
   
   - **Encryption Key:** 
     - Type `key 1` (This **deselects** the first key; the `*` disappears).
     - Type `key 2` (A `*` appears next to the second subkey).
     - Type `keytocard`.
     - Select `2` (Encryption).
   
   - **Authentication Key:** 
     - Type `key 2` (Deselects the second key).
     - Type `key 3` (A `*` appears next to the third subkey).
     - Type `keytocard`.
     - Select `3` (Authentication).

   > **CRITICAL:** You MUST type the word `key` followed by the number (e.g., `key 1`). If you only type the number `1`, GPG will try to select a **User ID** (email) instead of a **Subkey**, resulting in an error.

3. **Save and Exit:** Type `save`. (Do not just exit; you must `save` to commit the "stub" creation).

4. **Verify:** `gpg --card-status`

## 4. Managing YubiKey PINs

It is highly recommended to change the default PINs before use.
- **Default PIN:** `123456`
- **Default Admin PIN:** `12345678`

### Steps to Change PINs:

1. **Open Card Edit:**
   ```bash
   gpg --card-edit
   ```

2. **Enable Admin Mode:**
   At the `gpg/card>` prompt, type:
   ```text
   admin
   ```

3. **Enter Password Menu:**
   Type:
   ```text
   passwd
   ```

4. **Select Action:**
   - **`1`**: Change the **User PIN** (required for daily signing/decryption).
   - **`3`**: Change the **Admin PIN** (required for administrative tasks).
   - **`4`**: Set a **Reset Code** (used to unblock a locked User PIN).

5. **Exit:**
   Type `q` to exit the passwd menu, then `q` again to exit the card editor.

> **Note:** If you enter the User PIN incorrectly 3 times, it will be locked. You can unblock it using the **Reset Code** (option `2` in the passwd menu) or the **Admin PIN**.

## 5. Programming Multiple YubiKeys (Redundancy)

If you have multiple YubiKeys (e.g., a Primary and a Backup), use the **Directory Duplication** method to program them easily.

1.  **Duplicate the GPG Home:**
    After running the script, create a copy of the generated directory for each YubiKey:
    ```bash
    cp -r gpg-<email> gpg-primary
    cp -r gpg-<email> gpg-backup
    ```

2.  **Program the Primary YubiKey:**
    ```bash
    export GNUPGHOME=$(pwd)/gpg-primary
    # Follow the "Hardware Transfer Steps" above
    ```

3.  **Program the Backup YubiKey:**
    *   Unplug the primary, plug in the backup.
    ```bash
    export GNUPGHOME=$(pwd)/gpg-backup
    # Follow the "Hardware Transfer Steps" above
    ```

### Switching Between YubiKeys
If GPG fails to recognize a different YubiKey than the one previously used, run:
```bash
gpg-connect-agent "scd serialno" "learn --force" /bye
```

## 5. Troubleshooting

### Error: "gpg: selecting card failed: No such device"
This usually happens because GPG and the system smart card daemon (`pcscd`) are conflicting.

**Fix:**
1.  Add `disable-ccid` to your GPG configuration:
    ```bash
    echo "disable-ccid" >> ~/.gnupg/scdaemon.conf
    ```
2.  Restart the services:
    ```bash
    gpgconf --kill gpg-agent
    gpgconf --kill scdaemon
    sudo systemctl restart pcscd
    ```
3.  Verify detection:
    ```bash
    gpg --card-status
    ```

## 6. Post-Setup: Using the YubiKey on your machine

After you have moved the keys to your YubiKey and deleted the temporary GPG directory, you need to "connect" your YubiKey to your regular GPG environment.

### Steps:

1. **Import your Public Key:**
   ```bash
   gpg --import backups/public.asc
   ```

2. **Fetch Secret Key Stubs:**
   Plug in your YubiKey and run:
   ```bash
   gpg --card-status
   ```
   *(GPG will see the keys on the card and automatically create "stubs" in your local keychain).*

3. **Set Ultimate Trust:**
   You must tell GPG that you trust your own key ultimately so that it can be used for signing and encryption without warnings.
   ```bash
   gpg --edit-key <your_email>
   ```
   - Type `trust`.
   - Select `5` (I trust ultimately).
   - Type `y` to confirm.
   - Type `quit`.

4. **Verify:**
   ```bash
   gpg -K
   ```
   You should see your key listed with `ssb>` (the `>` indicates the key is on a smartcard).

## Security Recommendations

1. **Master Key Storage:** Store `master.asc` and `revoke.asc` on a secure, encrypted offline drive.
2. **Clean up:** After moving keys and verifying backups, delete the local `gpg-<email>` or temporary directory.
3. **Redundancy:** If possible, import the subkeys onto a second YubiKey as a backup using `subkeys.asc`.
