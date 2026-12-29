from pathlib import Path
p = Path("security/apparmor/lsm.c")
s = p.read_text()
fn = "static void apparmor_task_getsecid("
hook = "LSM_HOOK_INIT(task_getsecid, apparmor_task_getsecid),"
assert s.count(fn) == s.count(hook) == 1 and 'LSM_HOOK_INIT(cred_getsecid,' not in s
assert 'security_cred_getsecid(proc->cred, &secid)' in Path('drivers/android/binder.c').read_text()
s = s.replace(fn, """static void apparmor_cred_getsecid(const struct cred *cred, u32 *secid)
{
	struct aa_label *label = aa_get_newest_cred_label(cred);

	*secid = label->secid;
	aa_put_label(label);
}

""" + fn)
p.write_text(s.replace(hook, hook + "\n\tLSM_HOOK_INIT(cred_getsecid, apparmor_cred_getsecid),"))
