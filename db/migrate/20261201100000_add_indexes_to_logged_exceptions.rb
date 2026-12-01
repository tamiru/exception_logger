# The list sorts by created_at and the sidebar groups by exception_class and by
# controller/action. Without indexes each of these is a full scan with a filesort over rows
# that carry tens of KB of text.
class AddIndexesToLoggedExceptions < ActiveRecord::Migration[4.2]
  def up
    add_index :logged_exceptions, :created_at unless index_exists?(:logged_exceptions, :created_at)
    add_index :logged_exceptions, :exception_class unless index_exists?(:logged_exceptions, :exception_class)
    unless index_exists?(:logged_exceptions, %i[controller_name action_name])
      add_index :logged_exceptions, %i[controller_name action_name]
    end
  end

  def down
    remove_index :logged_exceptions, :created_at if index_exists?(:logged_exceptions, :created_at)
    remove_index :logged_exceptions, :exception_class if index_exists?(:logged_exceptions, :exception_class)
    if index_exists?(:logged_exceptions, %i[controller_name action_name])
      remove_index :logged_exceptions, %i[controller_name action_name]
    end
  end
end
