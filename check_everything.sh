root_dir=$(pwd)
for dir in */; do
  [ -d "$dir" ] || continue
  (cd "$root_dir/$dir" && cargo check)
done
