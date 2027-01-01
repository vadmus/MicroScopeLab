function opt = dcfiDialog(parent,d)
% Select integration mode and maximum incremental displacement.
opt = [];
cap = floor((min(d.width,d.height)-1)/2);
win = uifigure('Name','DCFI  |  Drift-Corrected Frame Integration', ...
    'WindowStyle','modal','Visible','off','Tag','dcfiDialog', ...
    'Resize','off','Position',[100 100 486 342]);
guard = onCleanup(@() dispose(win)); %#ok<NASGU>
win.Position(1:2) = max([10 35],parent.Position(1:2)+(parent.Position(3:4)-win.Position(3:4))/2);
g = uigridlayout(win,[7 1],'RowHeight',{26,40,32,22,32,'1x',34}, ...
    'Padding',[18 16 18 16],'RowSpacing',7,'BackgroundColor',[1 1 1]);
uilabel(g,'Text',d.label,'FontWeight','bold','FontSize',16,'Interpreter','none');
uilabel(g,'WordWrap','on','Text',sprintf(['Вся серия (%d кадр.). Отсчёт от первого кадра. ' ...
    'Выбирайте исходную серию до накопления и фильтрации.'],d.count));
mode = uidropdown(g,'Items',{'Среднее по кадрам','Сумма кадров'}, ...
    'ItemsData',{'mean','sum'},'Value','mean','Tag','dcfiMode');
uilabel(g,'Text',sprintf('Предел сдвига между соседними кадрами по каждой оси (1–%d px)',cap));
step = uieditfield(g,'numeric','Limits',[1 cap],'RoundFractionalValues','on', ...
    'Value',min(8,cap),'Tag','dcfiStep');
uilabel(g,'WordWrap','on','Text',['Шаг уточнения сдвига — 0,05 px. Сохраняется общая область всех кадров. ' ...
    'Если видна периодическая решётка, задайте предел меньше расстояния между соседними пиками корреляции.']);
row = uigridlayout(g,[1 2],'Padding',[0 0 0 0],'BackgroundColor',[1 1 1]);
uibutton(row,'Text','Отмена','ButtonPushedFcn',@(~,~) delete(win));
uibutton(row,'Text','Создать слой','Tag','applyDCFI','ButtonPushedFcn',@accept, ...
    'BackgroundColor',[0 .4 .41],'FontColor',[1 1 1],'FontWeight','bold');
win.Visible = 'on'; uiwait(win);
    function accept(~,~)
        opt = struct('mode',mode.Value,'maxStep',step.Value);
        delete(win);
    end
end
function dispose(win)
if isvalid(win), delete(win); end
end
