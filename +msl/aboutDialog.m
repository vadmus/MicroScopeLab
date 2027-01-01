function win = aboutDialog(parent)
% The right-hand illustration is a synthetic lattice, generated locally.
ink = [.065 .125 .18]; teal = [0 .4 .41];
win = uifigure('Name','About MicroScopeLab','Color',[1 1 1], ...
    'Position',[100 100 580 362],'Resize','off','Visible','off', ...
    'WindowStyle','modal','Tag','aboutDialog','WindowKeyPressFcn',@key);
win.Position(1:2) = max([10 35],parent.Position(1:2)+(parent.Position(3:4)-win.Position(3:4))/2);
uiimage(win,'Position',[351 1 230 362],'ImageSource',lattice(),'ScaleMethod','stretch');
uilabel(win,'Position',[373 290 200 36],'Text','MicroScope Lab', ...
    'FontSize',23,'FontWeight','bold','FontColor',[1 1 1]);
uilabel(win,'Position',[374 271 180 19],'Text','S T E M    /    E M D', ...
    'FontSize',12,'FontWeight','bold','FontColor',[.39 .93 .83]);
uilabel(win,'Position',[27 234 310 38],'Text','MicroScope Lab', ...
    'FontSize',24,'FontWeight','bold','FontColor',ink);
uilabel(win,'Position',[28 206 310 26],'Text','Просмотр и обработка STEM-изображений', ...
    'FontSize',13,'FontColor',teal);
uilabel(win,'Position',[28 157 310 24],'Text','© 2026 MicroScope Lab contributors', ...
    'FontColor',ink);
uilabel(win,'Position',[28 135 310 22],'Text','MIT License','FontColor',[.30 .38 .45]);
uilabel(win,'Position',[28 51 140 21],'Text','Версия','FontColor',teal);
uilabel(win,'Position',[27 21 140 34],'Text','0.2.1','FontSize',22, ...
    'FontWeight','bold','FontColor',ink,'Tag','aboutVersion');
uibutton(win,'Text','Закрыть','Position',[202 25 118 34],'FontWeight','bold', ...
    'BackgroundColor',teal,'FontColor',[1 1 1],'ButtonPushedFcn',@(~,~) delete(win));
win.Visible = 'on';
    function key(~,event)
        if strcmp(event.Key,'escape'), delete(win); end
    end
end

function rgb = lattice()
[x,y] = meshgrid(1:460,1:724);
u = (.94*x+.342*y)/80; v = (-.342*x+.94*y)/80;
v = v/(sqrt(3)/2); u = u-v/2;
a = u-round(u); b = v-round(v);
r2 = a.^2+a.*b+b.^2;
light = min(1,y/724).^1.7.*(.52+.48*x/460);
spots = light.*(.68*exp(-r2/.011)+.34*exp(-r2/.052));
rgb = uint8(cat(3,15+78*spots,34+94*light+137*spots,49+93*light+101*spots));
end
