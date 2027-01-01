#!/bin/bash
# Copyright 2026 The nest contributors
# SPDX-License-Identifier: Apache-2.0

# Shows that nest's tests find defects: breaks one thing in each of many copies of the can, and checks that the test
# named for it fails. The copies are packages of one build, which runs JOBS actions at a time (default 4).
#
#   tools/mutants.sh WORK [NAME...]
#
# WORK, which must not exist, gets the copies and the logs. NAMEs run only those mutants. The tests run with proofs off,
# since few contracts speak of a result and the proofs would accept most of these defects.

set -euo pipefail
root=$(dirname "$(dirname "$(realpath "$0")")")
[ $# -ge 1 ] || { echo "usage: $0 WORK [NAME...]" >&2; exit 2; }
[ ! -e "$1" ] || { echo "error: $1 exists" >&2; exit 1; }
mkdir -p "$1"
work=$(realpath "$1")
shift
only=" $* "
names=()
tests=()

# copy NAME: a package with the can's code, whose proofs are off.
copy() {
  mkdir "$work/$1"
  cp -r "$root/src" "$root/specs" "$root/proofs" "$work/$1/"
  sed -E 's/^(rattle_library|rattle_test)\($/&\n    proved = False,/' "$root/BUILD.bazel" > "$work/$1/BUILD.bazel"
}

# mutant NAME TEST FILE OLD NEW: OLD must be in FILE exactly once.
mutant() {
  local name=$1 test=$2 file=$3 old=$4 new=$5 source none
  source=$(cat "$root/src/$file"; echo .)
  source=${source%.}
  none=${source//"$old"/}
  [ "$none" != "$source" ] || { echo "error: $name: $file has no such text" >&2; exit 1; }
  [ ${#none} = $((${#source} - ${#old})) ] || { echo "error: $name: $file has that text more than once" >&2; exit 1; }
  grep -F "fn $test()" "$root/src/tests.rt" > /dev/null || { echo "error: $name: there is no test $test" >&2; exit 1; }
  [ "$only" = "  " ] || [[ $only == *" $name "* ]] || return 0
  names+=("$name")
  tests+=("$test")
  copy "$name"
  printf '%s' "${source/"$old"/"$new"}" > "$work/$name/src/$file"
}

cp "$root/MODULE.bazel" "$work/"
copy unbroken

# Names.
mutant names-element section_1_4_names_are_checked name.rt 'if !(first == 0x3A || first == 0x5F || first >= 0x80) {' 'if !(first == 0x3A || first == 0x5F || first == 0x2D || first >= 0x80) {'
mutant names-attribute section_1_4_names_are_checked name.rt 'u == 0x2F || u == 0x3D || u == 0x3E' 'u == 0x2F || u == 0x3E'
mutant names-xmlns section_1_4_names_are_checked name.rt 'if ns == Namespace::Xmlns && !qualified_is_xmlns && !prefix_is_xmlns {' 'if false {'
mutant names-prefix section_1_4_names_are_checked name.rt 'if prefix.is_some() && ns.is_none() {' 'if false {'

# The names of namespaces.
mutant namespace-element a_namespaces_name_is_kept_once_whoever_gives_it node.rt '        let namespace = self.own_namespace(namespace);
        let id = self.add(Kind::Element' '        let id = self.add(Kind::Element'
mutant namespace-attribute a_namespaces_name_is_kept_once_whoever_gives_it content.rt '        let mut attribute = attribute;
        attribute.namespace = self.own_namespace(attribute.namespace);' ''
mutant namespace-attr a_namespaces_name_is_kept_once_whoever_gives_it node.rt '        let namespace = self.own_namespace(namespace);
        self.add(Kind::Attr' '        self.add(Kind::Attr'
mutant namespace-text namespaces_are_the_same_by_their_text name.rt 'Arc::ptr_eq(&self.0, &other.0) || self.0 == other.0' 'Arc::ptr_eq(&self.0, &other.0)'
mutant namespace-kept names_of_namespaces_go_and_their_sweeps_cost_no_more_than_adding_them name.rt 'Arc::strong_count(name) > 1' 'true'
mutant namespace-swept names_of_namespaces_go_and_their_sweeps_cost_no_more_than_adding_them name.rt 'held.taken.saturating_mul(2).max(LEAST_SWEEP)' 'held.taken'
mutant namespace-gone names_of_namespaces_go_and_their_sweeps_cost_no_more_than_adding_them name.rt 'Arc::strong_count(name) > 1' 'false'

# Listeners and dispatch.
mutant listener-capture section_2_7_listeners_are_kept_apart_by_type_callback_and_capture events.rt 'Some(t) => same(&l.event_type, t) && l.callback == callback && l.capture == capture,' 'Some(t) => same(&l.event_type, t) && l.callback == callback,'
mutant passive-body section_2_7_listeners_are_kept_apart_by_type_callback_and_capture events.rt 'Ok(body == Some(n))' 'Ok(false)'
mutant load-window section_2_9_the_path_goes_from_the_target_to_the_window events.rt 'if name::is(&event.event_type, b"load") { None } else { window }' 'window'
mutant stop-immediate section_2_9_stopping_and_the_phases events.rt 'if event.stop_immediate_propagation {' 'if false {'
mutant stop section_2_9_stopping_and_the_phases events.rt 'if event.stop_propagation {' 'if false {'
mutant legacy-untrusted section_2_9_stopping_and_the_phases events.rt 'if self.found || !event.is_trusted ||' 'if self.found ||'
mutant passive-cancel a_dispatch_follows_what_its_listeners_change events.rt 'if self.cancelable && !self.in_passive_listener {' 'if self.cancelable {'
mutant bubbles event_dispatch_order_and_flags events.rt 'if !capturing && !at_target && !event.bubbles {' 'if false {'
mutant once event_dispatch_order_and_flags events.rt 'if listener.once {' 'if false {'
mutant capture-order event_dispatch_order_and_flags events.rt 'let index = if capturing { count - 1 - position }' 'let index = if capturing { position }'

# What may go where.
mutant valid-cycle invalid_mutations_throw_the_standard_exceptions mutate.rt '        if self.is_host_including_inclusive_ancestor(node, parent)? {
            return Err(Exception::HierarchyRequest);
        }
        if let Some(c) = child {
            if self.node(c)?.parent != Some(parent) {
                return Err(Exception::NotFound);
            }
        }
        let n = self.node(node)?;
        if !(n.is_fragment()' '        if let Some(c) = child {
            if self.node(c)?.parent != Some(parent) {
                return Err(Exception::NotFound);
            }
        }
        let n = self.node(node)?;
        if !(n.is_fragment()'
mutant valid-doctype-follows section_4_2_3_what_a_document_may_hold mutate.rt '                if self.doctype_following(c)? {
                    return' '                if false {
                    return'
mutant valid-doctype-itself section_4_2_3_what_a_document_may_hold mutate.rt 'if self.node(c)?.is_doctype() && !listed(exclude, c) {' 'if false {'
mutant valid-element-precedes section_4_2_3_what_a_document_may_hold mutate.rt 'if self.element_preceding(c)? {' 'if false {'
mutant valid-second-doctype section_4_2_3_what_a_document_may_hold mutate.rt 'if self.has_doctype_child_excluding(parent, exclude)? {' 'if false {'
mutant valid-excluded section_4_2_3_what_a_document_may_hold mutate.rt 'if !listed(exclude, c) && self.node(c)?.is_element() {' 'if self.node(c)?.is_element() {'
mutant valid-fragment-text section_4_2_3_what_a_document_may_hold mutate.rt '                if cn.is_text() {' '                if false {'
mutant insert-kinds insert_takes_only_what_a_parent_can_hold mutate.rt '|| !(n.is_fragment() || n.is_doctype()' '|| !(n.is_attr() || n.is_document() || n.is_fragment() || n.is_doctype()'
mutant insert-shadow-root section_4_2_3_inserting_a_shadow_root_inserts_its_children node.rt 'Kind::Fragment { .. } | Kind::ShadowRoot(_) => true,' 'Kind::Fragment { .. } => true,'
mutant shadow-refused section_4_8_a_shadow_root_is_attached_once_to_elements_that_may_have_one slots.rt 'if element.refuses_shadow || ' 'if '
mutant replace-shadow-root section_4_2_3_inserting_a_shadow_root_inserts_its_children mutate.rt '        if !self.node(node)?.is_fragment() {' '        if true {'
mutant insert-cycle insert_never_makes_a_cycle mutate.rt '            || self.is_host_including_inclusive_ancestor(node, parent)?
' ''
mutant insert-itself an_insert_before_a_stranger_changes_nothing mutate.rt '            if c == node {' '            if false {'
mutant depth depth_limit_is_enforced mutate.rt '> MAX_DEPTH + 1 {' '> MAX_DEPTH + 2 {'

# What a change does and tells.
mutant insert-connected section_4_2_3_an_insertion_tells_its_steps_in_order mutate.rt '        if self.is_connected(parent)? {' '        if true {'
mutant insert-fragment-record section_4_2_3_an_insertion_tells_its_steps_in_order mutate.rt '            self.queue_tree_record(node, &nodes[..0], &nodes, None, None)?;' ''
mutant insert-previous section_4_2_3_an_insertion_tells_its_steps_in_order mutate.rt 'self.queue_tree_record(parent, &nodes, &nodes[..0], previous, child)?;' 'self.queue_tree_record(parent, &nodes, &nodes[..0], None, child)?;'
mutant remove-next section_4_2_3_removing_and_replacing_leave_their_records mutate.rt 'self.queue_tree_record(parent, &removed[..0], &removed, previous, next)?;' 'self.queue_tree_record(parent, &removed[..0], &removed, previous, None)?;'
mutant replace-reference section_4_2_3_removing_and_replacing_leave_their_records mutate.rt '        if reference == Some(node) {
            reference = self.next_sibling(node)?;
        }
        let previous' '        let previous'
mutant replace-all-record section_4_2_3_removing_and_replacing_leave_their_records mutate.rt 'self.queue_tree_record(parent, &added, &removed, None, None)?;' 'self.queue_tree_record(parent, &added, &[], None, None)?;'
mutant move-root section_4_2_3_a_move_neither_removes_nor_inserts mutate.rt 'if self.shadow_including_root(parent)? != self.shadow_including_root(node)? {' 'if false {'
mutant move-records section_4_2_3_a_move_neither_removes_nor_inserts mutate.rt 'self.queue_tree_record(old_parent, &moved[..0], &moved, old_previous, old_next)?;' 'self.queue_tree_record(old_parent, &moved[..0], &moved, None, None)?;'
mutant move-itself section_4_2_3_a_move_neither_removes_nor_inserts mutate.rt '        if reference == Some(node) {
            reference = self.next_sibling(node)?;
        }
        self.move_valid' '        self.move_valid'
mutant adopt-attrs section_4_5_adopting_takes_all_that_belongs_to_a_node mutate.rt '                    self.node_mut(a)?.document = target;' ''
mutant adopt-contents section_4_5_adopting_takes_all_that_belongs_to_a_node mutate.rt '                    work.push((c, owner));' '                    let _ = (c, owner);'
mutant adopt-document a_document_is_never_adopted mutate.rt '        if self.node(node)?.is_document() {
            return Err(Exception::NotSupported);' '        if false {
            return Err(Exception::NotSupported);'
mutant form-parted a_form_owner_goes_when_the_two_part mutate.rt '        if has_form {' '        if false {'
mutant form-together a_form_owner_goes_when_the_two_part mutate.rt 'if self.node(form).is_err() || self.root(form)? != tree {' 'if true {'

mutant replace-late a_change_that_meets_a_limit_changes_nothing mutate.rt '&[child])?;
        self.prepare(node, parent)?;' '&[child])?;'
mutant adopt-late a_change_that_meets_a_limit_changes_nothing mutate.rt '        self.make_room(node, document)?;
        if' '        if'
mutant insert-late a_change_that_meets_a_limit_changes_nothing mutate.rt '        self.make_room(node, document)
' '        let _ = document;
        Ok(())
'

# Parents' and children's methods.
mutant before-viable section_4_2_6_and_4_2_8_the_methods_of_parents_and_children api.rt '            viable = self.previous_sibling(s)?;' '            break;'
mutant after-viable section_4_2_6_and_4_2_8_the_methods_of_parents_and_children api.rt '            viable = self.next_sibling(s)?;' '            break;'
mutant replace-itself section_4_2_6_and_4_2_8_the_methods_of_parents_and_children api.rt '        let done = if self.node(child)?.parent == Some(parent) {' '        let done = if true {'
mutant adjacent-after section_4_2_6_and_4_2_8_the_methods_of_parents_and_children api.rt '            let next = self.next_sibling(element)?;' '            let next: Option<NodeId> = None;'
mutant fragment-left appending_several_nodes_leaves_nothing_but_them api.rt '        self.release_whole(passed)' '        Ok(())'
mutant fragment-told appending_several_nodes_leaves_nothing_but_them api.rt '*old_ancestor == passed,' 'false,'
mutant text-left a_failed_call_leaves_no_nodes api.rt '        self.release_whole(converted.node)' '        Ok(())'
mutant adjacent-text-left a_failed_call_leaves_no_nodes api.rt '        let Some((parent, child)) = self.adjacent(element, position)? else { return Ok(()) };
        let document = self.node(element)?.document;
        let text = self.create_text(document, data)?;' '        let document = self.node(element)?.document;
        let text = self.create_text(document, data)?;
        let Some((parent, child)) = self.adjacent(element, position)? else { return Ok(()) };'
mutant xml-left a_failed_call_leaves_no_nodes api.rt '                Err(error) => {
                    self.release_whole(document)?;' '                Err(error) => {'
mutant xhtml section_4_5_what_a_document_makes api.rt 'if html || xhtml { Namespace::Html }' 'if html { Namespace::Html }'

# Lists, ids and comparing.
mutant tag-lowered section_4_2_10_lists_of_elements query.rt 'if e.namespace.is_html() { is_same(&q, &lowered) } else' 'if true { is_same(&q, &lowered) } else'
mutant class-quirks section_4_2_10_lists_of_elements query.rt 'if quirks { name::equal' 'if false { name::equal'
mutant id-first section_4_2_4_the_first_element_with_an_id query.rt '        if found.len() < 2 {' '        if true {'
mutant id-former section_4_2_4_the_first_element_with_an_id query.rt 'Ok(dom.attribute_value(element, b"id")?.as_deref() == Some(id))' 'Ok(true)'
mutant id-shared section_4_2_4_the_first_element_with_an_id mutate.rt '                self.note_names(*element, true);' ''
mutant equal-value section_4_4_nodes_are_equal_by_all_they_have query.rt 'if a1.namespace == a2.namespace && is_same(&a1.local, &a2.local) && is_same(&a1.value, &a2.value) {' 'if a1.namespace == a2.namespace && is_same(&a1.local, &a2.local) {'
mutant equal-children section_4_4_nodes_are_equal_by_all_they_have query.rt 'if !same_fields || nx.children.len() != ny.children.len() {' 'if !same_fields {'
mutant position-attributes section_4_4_positions_text_and_normalizing query.rt '                        if a.node == attr1 {' '                        if a.node == attr2 {'
mutant namespace-default section_4_4_namespaces_are_looked_up_from_a_node_outward query.rt 'return Ok(if a.value.len() > 0 { Some(name::copy(&a.value)) } else { None });' 'if a.value.len() > 0 { return Ok(Some(name::copy(&a.value))); }'

# Data and cloning.
mutant normalize-other section_4_4_positions_text_and_normalizing content.rt '                Kind::Text(kept) => kept.len(),' '                Kind::Text(kept) | Kind::Comment(kept) => kept.len(),'
mutant split-order section_4_10_and_4_11_data_is_counted_in_code_units content.rt '            self.insert_valid(new_node, parent, next, false)?;' '            self.insert_valid(new_node, parent, next, true)?;'
mutant clone-started section_4_4_cloning_keeps_what_each_kind_has content.rt '                self.element_mut(copy)?.script.already_started = e.script.already_started;' ''
mutant clone-contents section_4_4_cloning_keeps_what_each_kind_has content.rt '                work.push((sc, cc, Some(contents_document)));' '                let _ = (sc, cc, contents_document);'
mutant clone-document section_4_4_cloning_keeps_what_each_kind_has content.rt 'let document = if is_document { Some(root_copy) } else { document };' 'let document = if is_document { None } else { document };'
mutant clone-left a_store_holds_no_more_than_its_limit content.rt '            self.release_whole(root_copy)?;' ''
mutant clone-effects a_store_holds_no_more_than_its_limit content.rt '            self.effects.truncate(steps);' ''
mutant note-kept a_note_is_of_an_attributes_value content.rt 'core::mem::swap(&mut old, &mut a.value);
            a.note = None;' 'core::mem::swap(&mut old, &mut a.value);'
mutant note-cloned a_note_is_of_an_attributes_value content.rt '                    own.note = a.note;' ''
mutant attribute-twice section_4_9_attributes_by_name_and_by_namespace content.rt 'if self.attribute_index_by_ns(element, &attribute.namespace, &attribute.local)?.is_some() {' 'if false {'
mutant attribute-planted section_4_9_attributes_by_name_and_by_namespace content.rt '        own.node = None;' ''
mutant attributes-twice attributes_given_at_once_are_as_those_given_one_after_another content.rt '        if last == Some(name) {' '        if false {'
mutant attributes-there attributes_given_at_once_are_as_those_given_one_after_another content.rt 'if !all_differ(&self.element(element)?.attributes, &given) {' 'if !all_differ(&[], &given) {'
mutant attributes-own attributes_given_at_once_are_as_those_given_one_after_another content.rt '            attribute.namespace = self.own_namespace(attribute.namespace);
            attribute.node = None;' '            attribute.node = None;'
mutant attributes-planted attributes_given_at_once_are_as_those_given_one_after_another content.rt '            attribute.node = None;
            given' '            given'
mutant attributes-square attributes_given_at_once_take_time_that_grows_with_their_number content.rt '        for attribute in given {
            self.append_valid(element, attribute)?;' '        for attribute in given {
            self.append_attribute(element, attribute)?;'
mutant attr-replaced section_4_9_an_attr_takes_the_place_of_another attr.rt '                *value = name::copy(&attribute.value);' ''
mutant nonce-changed a_nonce_can_be_hidden attr.rt 'if namespace.is_none() && name::is(local, b"nonce") {' 'if false {'
mutant form-kind a_form_owner_is_a_form content.rt 'if !self.node(owner)?.is_html_element(b"form") {' 'if false {'

# Observers.
mutant observe-filter section_4_3_observers_get_what_they_asked_for observe.rt 'if !listed || !namespace_is_null {' 'if !listed {'
mutant observe-subtree section_4_3_observers_get_what_they_asked_for observe.rt 'if node != target && !o.subtree {' 'if false {'
mutant observe-again section_4_3_observers_get_what_they_asked_for observe.rt '                        r.options = options;' '                        let _ = options;'
mutant observe-order section_4_3_observers_get_what_they_asked_for observe.rt '        pending.sort();' '        pending.reverse();'
mutant observe-disconnect section_4_3_observers_get_what_they_asked_for observe.rt '        self.observer_mut(observer)?.records = Vec::new();' '        self.observer_mut(observer)?;'
mutant observe-old mutation_records_in_order observe.rt 'kind == RecordKind::CharacterData && o.character_data_old_value' 'false'
mutant observe-transient mutation_records_in_order observe.rt '            let notified = r.source.is_some() && {' '            let notified = false && {'
mutant options-old section_4_3_1_options_that_ask_for_nothing_are_refused observe.rt 'if attribute_old_value && !attributes {' 'if false {'
mutant options-implied section_4_3_1_options_that_ask_for_nothing_are_refused observe.rt 'if init.character_data_old_value.is_some() && character_data.is_none() {' 'if false {'

# Traversal.
mutant iterator-before section_6_1_an_iterator_follows_removals_both_ways traversal.rt '        if pointer.before {' '        if false {'
mutant iterator-root section_6_1_an_iterator_follows_removals_both_ways traversal.rt '|| self.is_inclusive_ancestor(removed, root)? {' '|| false {'
mutant iterator-released an_iterator_ends_with_its_root traversal.rt '            if self.node(it.root).is_ok() {' '            if true {'
mutant iterator-dropped a_dropped_iterator_is_stale traversal.rt '                self.iterators.list.remove(at);' '                let _ = at;'
mutant walker-rejected a_walker_sees_through_skipped_nodes_and_never_into_rejected_ones traversal.rt 'if !self.above && answer != FilterResult::Reject {' 'if !self.above {'
mutant walker-parent a_walker_sees_through_skipped_nodes_and_never_into_rejected_ones traversal.rt '            if self.above && sideways {' '            if false {'

# Tokens and processing instructions.
mutant token-replace section_7_1_token_lists tokens.rt '                    if j != i && j < set.len() {' '                    if false {'
mutant token-absent section_7_1_token_lists tokens.rt 'if self.attribute_value(element, attribute)?.is_none() && set.len() == 0 {' 'if false {'
mutant dataset-hyphen section_7_1_token_lists tokens.rt 'if rest[i] == 0x2D && i + 1 < rest.len() && is_lower(rest[i + 1]) {' 'if rest[i] == 0x2D && i + 1 < rest.len() {'
mutant pi-twice processing_instruction_attributes_follow_the_pseudo_attribute_rules pi.rt '            if is_same(existing, &attribute_name) {' '            if false {'
mutant pi-updated processing_instruction_attributes_follow_the_pseudo_attribute_rules content.rt '                if !pi_attributes_updated {' '                if false {'

# The store.
mutant limit a_store_holds_no_more_than_its_limit node.rt 'if self.live >= self.limit {' 'if self.live > self.limit {'
mutant template-left a_store_holds_no_more_than_its_limit node.rt '                self.release_whole(id)?;
                return Err(error);' '                return Err(error);'
mutant release-inside only_a_whole_tree_is_released node.rt '        if self.holder(root)? != root {' '        if false {'
mutant release-owner releasing_forgets_what_was_on_the_nodes node.rt '                if node.document == document && self.holder(id)? != document {' '                if false {'
mutant release-registrations releasing_forgets_what_was_on_the_nodes observe.rt '            if self.node(r.node).is_ok() {' '            if true {'
mutant release-listeners releasing_forgets_what_was_on_the_nodes node.rt '            self.remove_all_event_listeners(crate::events::Target::Node(id));' ''
mutant release-template-owner releasing_forgets_what_was_on_the_nodes node.rt '            if self.node(owner).is_ok() {' '            if true {'
mutant sibling-previous section_4_2_6_and_4_2_8_the_methods_of_parents_and_children node.rt 'Ok(if at > 0 && at - 1 < siblings.len() { Some(siblings[at - 1]) } else { None })' 'Ok(if at > 1 && at - 1 < siblings.len() { Some(siblings[at - 1]) } else { None })'
mutant place random_mutations_keep_the_tree_invariants mutate.rt '            node.parent = Some(parent);' ''

# Many nodes.
mutant batch-iterators all_children_go_in_one_as_they_go_one_after_another mutate.rt '        self.node_iterator_pre_remove_children(parent)?;
' ''
mutant batch-iterator-after all_children_go_in_one_as_they_go_one_after_another traversal.rt '            Some(node) if pointer.before => Pointer { node, before: true },
' ''
mutant batch-iterator-candidate all_children_go_in_one_as_they_go_one_after_another traversal.rt 'Some(c) => Some(self.adjust_out_of(c, parent, after)?),' 'Some(c) => Some(c),'
mutant batch-forms all_children_go_in_one_as_they_go_one_after_another mutate.rt '        self.part_forms(&children, parent)?;
' ''
mutant batch-form-tree all_children_go_in_one_as_they_go_one_after_another mutate.rt '|| self.root(form)? != tree {' '{'
mutant batch-transient all_children_go_in_one_as_they_go_one_after_another mutate.rt '            self.add_transient_observers(c, parent)?;
' ''
mutant shift-insert a_child_is_found_near_its_place_whatever_came_before_it mutate.rt '        self.note_shift(parent, place, nodes.len())?;
' ''
mutant shift-remove a_child_is_found_near_its_place_whatever_came_before_it mutate.rt '        self.note_shift(parent, at, 1)?;
' ''
mutant shift-places a_child_is_found_near_its_place_whatever_came_before_it node.rt '                self.node_mut(child)?.place = index;' '                let _ = child;'
mutant listener-moved listeners_stay_with_their_targets events.rt '            self.listeners.places.insert(last.0, i);
' ''
mutant listener-empty listeners_stay_with_their_targets events.rt '            if list.len() > 0 {
                return;
            }
        }' '            return;
        }'
mutant inert-left documents_with_templates_come_and_go node.rt '&& !self.owns_others(owner)? {' '&& false {'
mutant inert-early documents_with_templates_come_and_go node.rt 'self.holder(owner)? == owner && !self.owns_others(owner)? {' 'self.holder(owner)? == owner {'
mutant observer-pending observers_and_iterators_are_given_back observe.rt '        self.observers.pending = pending;
' '        let _ = pending;
'
mutant data-after section_4_10_and_4_11_data_is_counted_in_code_units content.rt 'after.get(count..)' 'after.get(0..)'

# Shadow trees.
mutant shadow-any-host section_4_8_a_shadow_root_is_attached_once_to_elements_that_may_have_one slots.rt 'HOSTS.iter().any(|known| name::is(&element.local, known))' 'true'
mutant shadow-twice section_4_8_a_shadow_root_is_attached_once_to_elements_that_may_have_one slots.rt 'if !known.declarative || known.init.is_open != init.is_open {' 'if false {'
mutant shadow-disconnected section_4_2_2_a_shadow_tree_is_a_tree_of_its_own node.rt 'let root = self.shadow_including_root(id)?;' 'let root = self.root(id)?;'
mutant shadow-effects section_4_2_3_what_is_in_a_shadow_tree_comes_goes_and_is_adopted_with_its_host mutate.rt 'let descendants = self.shadow_including_subtree(root)?;' 'let descendants = self.subtree(root)?;'
mutant shadow-move section_4_2_3_a_node_moves_into_a_shadow_tree_of_its_document mutate.rt 'if self.shadow_including_root(parent)? != self.shadow_including_root(node)? {' 'if self.root(parent)? != self.root(node)? {'
mutant shadow-depth the_depth_counts_through_hosts slots.rt 'if name::sum_capped(self.depth(host)?, 1) > MAX_DEPTH {' 'if false {'
mutant slot-last-name section_4_2_2_3_slots_are_assigned_the_children_of_their_names slots.rt 'for &slot in slots.iter().rev() {' 'for &slot in slots.iter() {'
mutant slot-rename section_4_2_2_3_slots_are_assigned_the_children_of_their_names slots.rt 'name::is(local, b"name") && self.is_slot(element)?' 'false'
mutant slot-signal-twice section_4_2_2_5_a_slot_is_signaled_once_as_what_it_shows_changes slots.rt 'if self.slots.waiting.insert(slot) {' 'if true {'
mutant slot-by-hand section_4_2_2_4_slots_are_assigned_by_hand slots.rt 'if self.node(node).map_or(false, |node| node.parent == Some(host)) {' 'if true {'
mutant slot-given-before section_4_2_2_4_slots_are_assigned_by_hand slots.rt '} else if nodes.iter().any(|node| self.slots.given_to.contains_key(node)) {' '} else if false {'
mutant slot-other-tree section_4_2_2_4_slots_are_assigned_by_hand slots.rt '            told.insert(self.root(loser)?);' ''
mutant flat-unassigned the_flat_tree_has_shadow_trees_and_what_slots_are_assigned slots.rt 'if self.slots.assigned.contains_key(&parent) { None } else { Some(parent) }' 'Some(parent)'
mutant clone-root section_4_4_a_clone_has_the_shadow_root_that_is_clonable content.rt 'Some(root) => Ok(self.shadow_data(root)?.init.clonable),' 'Some(_) => Ok(true),'
mutant event-composed section_2_9_an_event_crosses_shadow_roots_as_its_listeners_may_see events.rt 'if !event.composed && first == Some(n) { None }' 'if false { None }'
mutant event-target section_2_9_an_event_crosses_shadow_roots_as_its_listeners_may_see events.rt 'path.push(self.path_item(parent, Some(parent), related, slot_in_closed_tree)?);' 'path.push(self.path_item(parent, None, related, slot_in_closed_tree)?);'
mutant event-closed section_2_9_an_event_crosses_shadow_roots_as_its_listeners_may_see events.rt 'Kind::ShadowRoot(data) => !data.init.is_open,' 'Kind::ShadowRoot(_) => false,'
mutant event-hidden section_2_9_a_target_is_in_a_shadow_tree_as_it_was_when_the_dispatch_began events.rt '            self.hidden = hidden;' ''
mutant event-stopped section_2_9_a_stopped_event_has_the_targets_that_the_outermost_may_see events.rt '            if event.stop_propagation {
                continue;' '            if event.stop_propagation {
                return false;'
mutant slot-forgotten many_slots_are_signaled_and_released_in_a_time_that_grows_with_them slots.rt '            self.waiting.remove(&node);' ''
mutant event-related section_2_9_a_related_target_is_the_one_that_a_listener_may_see events.rt '} else if related == Some(parent) {' '} else if false {'

[ ${#names[@]} -gt 0 ] || { echo "error: no mutant has such a name" >&2; exit 1; }
status=0
(cd "$work" && "$root/tools/bazel.sh" test --keep_going --jobs="${JOBS:-4}" --test_output=errors //...) > "$work/build.log" 2>&1 || status=$?
(cd "$work" && "$root/tools/bazel.sh" shutdown)
log_of() { echo "$work/bazel-testlogs/$1/nest_test/test.log"; }

# Without a defect every test has to pass, or a failure would say nothing. Bazel's status is 3 when only tests fail.
[ "$status" = 3 ] || { echo "error: the build ended with $status and not with failed tests: see $work/build.log" >&2; exit 1; }
grep -E '^//unbroken:nest_test .*PASSED' "$work/build.log" > /dev/null ||
  { echo "error: the tests do not pass on the code as it is: see $work/build.log" >&2; exit 1; }

missed=0
for i in "${!names[@]}"; do
  name=${names[i]}
  test=${tests[i]}
  if grep -E "$test.*(FAILED|failed)|(FAILED|failed).*$test" "$(log_of "$name")" > /dev/null; then
    echo "found   $name: the test $test fails"
  else
    echo "MISSED  $name: the test $test does not fail: see $(log_of "$name")"
    missed=1
  fi
done
[ $missed = 0 ] || exit 1
echo "every defect was found: ${#names[@]}"
