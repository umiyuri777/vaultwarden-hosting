# Vaultwarden on GCE（Tailscale 経由・無料枠構成）

GCE の e2-micro 1 台で Vaultwarden を動かし、Tailscale の tailnet 内からだけ HTTPS でアクセスする構成です。
データは毎日 GCS にバックアップします。

```
自分の端末 ──(Tailscale)──▶ VM: tailscale serve (HTTPS :443) ──▶ Vaultwarden (127.0.0.1:8080)
                                                                     │ 毎日 3:00 JST
                                                                     ▼
                                                              GCS バケット（30日保持）
```

## 料金（すべて Always Free の範囲に収める設計）

| リソース | 構成 | 料金 |
|---|---|---|
| VM | e2-micro / us-west1 / 通常 VM 1 台 | 無料 |
| ディスク | 標準永続ディスク 10 GB | 無料（30 GB まで） |
| 外部 IPv4 | **付けない** | 付けると約 $3.6/月（無料枠は月 1 時間だけ） |
| 外部 IPv6 | 付ける | 無料 |
| 外向き通信 | Tailscale の通信など | 月 1 GB まで無料 |
| GCS | us-west1 / Standard / 30 日で自動削除 | 5 GB-月まで無料、同じリージョンの VM との転送は無料 |

注意点:
- 無料枠は**請求先アカウント単位**です。同じ請求先アカウントの別プロジェクトで e2-micro や US リージョンの GCS を使うと、無料枠を分け合うことになります。
- スナップショットや Cloud NAT は無料枠の対象外なので使っていません。
- 外部 IPv4 がないので、VM からインターネットへの通信（apt / Docker Hub / Tailscale）はすべて IPv6 で行います。

## 事前準備

### Tailscale
1. [管理画面](https://login.tailscale.com/admin) の **DNS** ページで **MagicDNS** と **HTTPS Certificates** を有効にする
2. **Settings → Keys → Generate auth key** で認証キーを作る
   - Reusable: オフ（1 回使えば十分）
   - Ephemeral: オフ
   - Pre-approved: デバイス承認を有効にしている場合はオン
   - 有効期限: 短めで OK（apply するまでの間だけ有効なら十分）

### GCP
```bash
gcloud auth application-default login
```

このあとのコマンドで使うので、プロジェクト ID を変数に入れておきます。

```bash
export PROJECT_ID=<プロジェクトID>
```

## デプロイ

```bash
cp terraform.tfvars.example terraform.tfvars
```

`terraform.tfvars` にプロジェクト ID と Tailscale の認証キーを書いてから実行します。

```bash
terraform init
```

```bash
terraform apply
```

apply が終わってから 3〜5 分ほどで起動スクリプトが完了します。進み具合は次で確認できます（`terraform output startup_log_command` と同じ）。

```bash
gcloud compute ssh vaultwarden --zone us-west1-b --project "$PROJECT_ID" --tunnel-through-iap -- sudo journalctl -u google-startup-scripts.service --no-pager
```

最後に `完了: https://vaultwarden.<tailnet名>.ts.net` と出れば OK です。

## デプロイ後にやること

1. **Tailscale のキー期限切れを無効にする**
   管理画面の Machines で `vaultwarden` の「…」→ **Disable key expiry**。これをしないと 180 日後に VM が tailnet から外れます。
2. **アカウントを作る**
   tailnet に入っている端末のブラウザで `https://vaultwarden.<tailnet名>.ts.net` を開き、アカウントを作成します。
3. **新規登録を閉じる**
   `terraform.tfvars` で `signups_allowed = false` にして `terraform apply` し、起動スクリプトを再実行します。

   ```bash
   gcloud compute ssh vaultwarden --zone us-west1-b --project "$PROJECT_ID" --tunnel-through-iap -- sudo google_metadata_script_runner startup
   ```
4. **Bitwarden アプリの設定**
   ログイン画面でサーバーを「セルフホスト」にして、上の URL を入れます。端末側で Tailscale が接続されている必要があります。

## 運用

### SSH
```bash
gcloud compute ssh vaultwarden --zone us-west1-b --project "$PROJECT_ID" --tunnel-through-iap
```

### Vaultwarden の更新

Vaultwarden のバージョンは [vaultwarden/compose.yaml](vaultwarden/compose.yaml) の `image:` のタグで固定しています。
新しいバージョンが出ると、Dependabot が週 1 回このタグを上げる PR を作ります（[.github/dependabot.yml](.github/dependabot.yml)）。

PR をマージしたら、手元で次の 3 つを実行します。

```bash
git pull
```

```bash
terraform apply
```

VM のメタデータの `vaultwarden-compose` が書き換わるだけで、VM は作り直されません。続けて起動スクリプトを再実行すると、新しいイメージを pull してコンテナを作り直します。

```bash
gcloud compute ssh vaultwarden --zone us-west1-b --project "$PROJECT_ID" --tunnel-through-iap -- sudo google_metadata_script_runner startup
```

Debian のセキュリティ更新と Tailscale は VM 上で自動更新されます。Terraform の Google プロバイダも Dependabot が月 1 回 PR を作ります。

#### Dependabot を動かすには
Dependabot は GitHub 上のリポジトリでしか動きません。このディレクトリを GitHub のリポジトリ（private で OK）に push すると、`.github/dependabot.yml` が読まれて自動で動き始めます。
`terraform.tfvars` と `terraform.tfstate` には認証キーが入っているので、`.gitignore` で除外してあります。`.terraform.lock.hcl` はコミットしてください。

### バックアップ
- 毎日 3:00（日本時間）に `gs://<プロジェクトID>-backup/vaultwarden-YYYYMMDDTHHMMSSZ.tar.gz` へアップロードされ、30 日で自動削除されます。
- VM の権限は「作成のみ」なので、VM からは既存のバックアップを消したり上書きしたりできません。
- 手動で今すぐ取る（VM 上で）:

  ```bash
  sudo systemctl start vaultwarden-backup.service && sudo journalctl -u vaultwarden-backup.service -n 5 --no-pager
  ```
- 一覧（手元の PC で）:

  ```bash
  gcloud storage ls gs://$PROJECT_ID-backup/
  ```

### リストア
手元の PC でバックアップを取ってきて VM に送ります。

```bash
gcloud storage cp gs://$PROJECT_ID-backup/vaultwarden-XXXX.tar.gz .
```

```bash
gcloud compute scp vaultwarden-XXXX.tar.gz vaultwarden:~ --zone us-west1-b --project "$PROJECT_ID" --tunnel-through-iap
```

VM 上で、今のデータを退避してから展開します（アーカイブの中身は `data/` ディレクトリです）。

```bash
cd /opt/vaultwarden && sudo docker compose down && sudo mv data data.old && sudo tar -xzf ~/vaultwarden-XXXX.tar.gz -C /opt/vaultwarden && sudo docker compose up -d
```

## 補足

- **tfstate に秘密情報が入ります。** `terraform.tfstate` と `terraform.tfvars` には Tailscale の認証キーが平文で入るので、Git にコミットしないでください（`.gitignore` 済み）。
- **マシン名と tailnet 名は公開されます。** Tailscale の HTTPS 証明書は公開の証明書透明性ログに載るため、`vaultwarden.<tailnet名>.ts.net` という名前自体は誰でも見られます。アクセスできるのは tailnet 内の端末だけです。
- **管理画面（/admin）は無効です。** 使いたくなったら `ADMIN_TOKEN` を設定してください。
- **`terraform destroy` しても VM のディスクごとデータが消えます。** バケットは中にバックアップが残っていると削除できないようにしてあります（`force_destroy = false`）。
